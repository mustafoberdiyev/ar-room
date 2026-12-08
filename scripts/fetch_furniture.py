#!/usr/bin/env python3
"""
Скачивает фотореалистичную мебель с Poly Haven (лицензия CC0) в формате USD
с текстурами 1k и упаковывает каждую модель в .usdz для RealityKit -> ios/Models.

Нужен пакет usd-core (pip install usd-core). Запускается в CI на macOS перед сборкой.
"""
import json
import os
import shutil
import sys
import tempfile
import urllib.request

from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils

# Наборы моделей: id на Poly Haven -> имя файла .usdz
SETS = {}
SETS["furniture"] = {
    "sofa_03": "ph_sofa",
    "modern_arm_chair_01": "ph_armchair",
    "mid_century_lounge_chair": "ph_lounge_chair",
    "coffee_table_round_01": "ph_coffee_table",
    "dining_table": "ph_dining_table",
    "dining_chair_02": "ph_dining_chair",
    "ClassicNightstand_01": "ph_nightstand",
    "wooden_bookshelf_worn": "ph_bookshelf",
    "Ottoman_01": "ph_ottoman",
}
# AR-игра «Кристальный квест»: сундук, бочка, камни, пень
SETS["game"] = {
    "treasure_chest": "ph_chest",
    "Barrel_01": "ph_barrel",
    "rock_moss_set_01": "ph_rocks",
    "tree_stump_01": "ph_stump",
}
RES = "1k"
API = "https://api.polyhaven.com/files/"
HEADERS = {"User-Agent": "ar-room-ci/1.0 (github.com/mustafoberdiyev/ar-room)"}

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "ios", "Models")   # переопределяется аргументом --out


def fetch(url, path=None):
    req = urllib.request.Request(url, headers=HEADERS)
    with urllib.request.urlopen(req, timeout=180) as r:
        data = r.read()
    if path:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(data)
    return data


def first_file_entry(by_format):
    """files['usd']['1k'] -> {'usd': {'url':..., 'include': {...}}}: берём первый вложенный словарь с url."""
    for v in by_format.values():
        if isinstance(v, dict) and "url" in v:
            return v
    raise KeyError("no file entry")


def root_prim(stage):
    p = stage.GetDefaultPrim()
    if p:
        return p
    for child in stage.GetPseudoRoot().GetChildren():
        return child
    raise RuntimeError("empty stage")


def convert(asset_id, out_name, work):
    files = json.loads(fetch(API + asset_id))
    entry = first_file_entry(files["usd"][RES])
    main_name = os.path.basename(entry["url"])
    main_path = os.path.join(work, main_name)
    fetch(entry["url"], main_path)

    for rel, inc in entry.get("include", {}).items():
        url = inc["url"] if isinstance(inc, dict) else inc
        dst = os.path.join(work, rel)
        fetch(url, dst)
        # .exr в usdz для iOS не годится -> берём ту же текстуру в jpg
        if rel.lower().endswith(".exr"):
            jpg_url = url.replace("/exr/", "/jpg/")[:-4] + ".jpg"
            try:
                fetch(jpg_url, dst[:-4] + ".jpg")
            except Exception as e:  # noqa: BLE001
                print(f"  ! no jpg for {rel}: {e}")

    # индекс скачанных файлов по имени: в USD текстуры указаны как "0/имя.jpg",
    # а скачиваются в textures/ — переписываем пути на реальные файлы
    index = {}
    for dirpath, _, names in os.walk(work):
        for n in names:
            index[n.lower()] = os.path.join(dirpath, n)

    def resolve(path):
        base = os.path.basename(path)
        stem, ext = os.path.splitext(base)
        for cand in (base, stem + ".jpg", stem + ".png"):
            if ext.lower() == ".exr" and cand == base:
                continue  # exr не берём
            hit = index.get(cand.lower())
            if hit:
                return hit
        return None

    stage = Usd.Stage.Open(main_path)
    previews = 0
    missing = []
    for prim in stage.Traverse():
        if not prim.IsA(UsdShade.Shader):
            continue
        shader = UsdShade.Shader(prim)
        if shader.GetIdAttr().Get() == "UsdPreviewSurface":
            previews += 1
        for inp in shader.GetInputs():
            v = inp.Get()
            if isinstance(v, Sdf.AssetPath) and v.path:
                real = resolve(v.path)
                if real:
                    inp.Set(Sdf.AssetPath(real))
                else:
                    missing.append(v.path)
    if missing:
        print(f"  ! {asset_id}: textures not found: {missing}")
    fixed = os.path.join(work, "fixed.usdc")
    stage.GetRootLayer().Export(fixed)

    up = UsdGeom.GetStageUpAxis(stage)
    mpu = UsdGeom.GetStageMetersPerUnit(stage) or 1.0
    src_root = root_prim(stage).GetPath()

    # Обёртка: Y вверх, метры — как ожидает RealityKit
    wrapper_path = os.path.join(work, "wrapper.usda")
    w = Usd.Stage.CreateNew(wrapper_path)
    UsdGeom.SetStageUpAxis(w, UsdGeom.Tokens.y)
    UsdGeom.SetStageMetersPerUnit(w, 1.0)
    top = UsdGeom.Xform.Define(w, "/Root")
    w.SetDefaultPrim(top.GetPrim())
    model = UsdGeom.Xform.Define(w, "/Root/Model")
    model.GetPrim().GetReferences().AddReference("./fixed.usdc", src_root)
    if up == UsdGeom.Tokens.z:
        model.AddRotateXOp().Set(-90.0)
    if abs(mpu - 1.0) > 1e-6:
        model.AddScaleOp().Set(Gf.Vec3f(mpu, mpu, mpu))
    w.GetRootLayer().Save()

    out_path = os.path.join(OUT, out_name + ".usdz")
    if os.path.exists(out_path):
        os.remove(out_path)
    if not UsdUtils.CreateNewARKitUsdzPackage(Sdf.AssetPath(wrapper_path), out_path):
        raise RuntimeError("usdz packaging failed")

    check = Usd.Stage.Open(out_path)
    cache = UsdGeom.BBoxCache(Usd.TimeCode.Default(), [UsdGeom.Tokens.default_, UsdGeom.Tokens.render])
    size = cache.ComputeWorldBound(check.GetPseudoRoot()).ComputeAlignedRange().GetSize()
    mb = os.path.getsize(out_path) / 1e6
    print(f"ok   {out_name}.usdz  {mb:.1f} MB  up={up} mpu={mpu} previewSurfaces={previews}  "
          f"size(m) W={size[0]:.2f} H={size[1]:.2f} D={size[2]:.2f}")
    import zipfile
    with zipfile.ZipFile(out_path) as z:
        print("     files:", ", ".join(n for n in z.namelist()))


def main():
    import argparse
    global OUT
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", default="furniture", choices=sorted(SETS))
    ap.add_argument("--out", default=OUT)
    args = ap.parse_args()
    OUT = os.path.abspath(args.out)
    assets = SETS[args.set]
    os.makedirs(OUT, exist_ok=True)
    ok = 0
    for asset_id, out_name in assets.items():
        work = tempfile.mkdtemp(prefix=asset_id + "_")
        try:
            convert(asset_id, out_name, work)
            ok += 1
        except Exception as e:  # noqa: BLE001
            print(f"FAIL {asset_id}: {e}")
        finally:
            shutil.rmtree(work, ignore_errors=True)
    print(f"Converted {ok} of {len(assets)} models ({args.set})")
    if ok < (5 if args.set == "furniture" else 2):
        sys.exit(1)


if __name__ == "__main__":
    main()
