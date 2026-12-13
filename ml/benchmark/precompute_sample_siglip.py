"""Precompute real Marqo-FashionSigLIP (75% Image + 25% Text) int8 embeddings for 29 sample garments."""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path

import open_clip
import torch
import torch.nn.functional as F
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from ml.fashion_core.model import quantize_embedding_int8

CASES_PATH = ROOT / "ml" / "benchmark" / "cases_closetmind.json"
IMG_DIR = ROOT / "apps" / "closetmind_web" / "public" / "assets" / "sample_garments"
OUT_PATH = ROOT / "ml" / "artifacts" / "sample_29_siglip.json"


def resolve_image_path(item_id: str) -> Path:
    filename = item_id.replace("sample_", "", 1) + ".jpg"
    path = IMG_DIR / filename
    if not path.exists():
        raise FileNotFoundError(f"Missing sample garment image: {path}")
    return path


def main() -> int:
    data = json.loads(CASES_PATH.read_text(encoding="utf-8"))
    items = data["items"]

    t_load0 = time.perf_counter()
    model, _, preprocess_val = open_clip.create_model_and_transforms("hf-hub:Marqo/marqo-fashionSigLIP")
    tokenizer = open_clip.get_tokenizer("hf-hub:Marqo/marqo-fashionSigLIP")
    model = model.eval()
    load_ms = (time.perf_counter() - t_load0) * 1000.0

    # Warmup 1 pass
    first_img = preprocess_val(Image.open(resolve_image_path(items[0]["id"])).convert("RGB")).unsqueeze(0)
    first_tok = tokenizer([items[0]["enLabel"]])
    with torch.no_grad():
        _ = model.encode_image(first_img)
        _ = model.encode_text(first_tok)

    embeddings_out: dict[str, dict] = {}
    latencies_ms: list[float] = []

    for it in items:
        img_path = resolve_image_path(it["id"])
        t0 = time.perf_counter()
        img_t = preprocess_val(Image.open(img_path).convert("RGB")).unsqueeze(0)
        tok_t = tokenizer([it["enLabel"]])
        with torch.no_grad():
            img_f = F.normalize(model.encode_image(img_t), p=2, dim=-1)
            txt_f = F.normalize(model.encode_text(tok_t), p=2, dim=-1)
            fused = F.normalize(0.75 * img_f + 0.25 * txt_f, p=2, dim=-1).squeeze(0).cpu().numpy()
        b64, scale = quantize_embedding_int8(fused)
        dt_ms = (time.perf_counter() - t0) * 1000.0
        latencies_ms.append(dt_ms)
        embeddings_out[it["id"]] = {
            "imgFile": img_path.name,
            "embeddingInt8Base64": b64,
            "scale": scale,
            "embedMs": round(dt_ms, 2),
        }

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "modelName": "Marqo/marqo-fashionSigLIP",
        "device": "cpu",
        "modelLoadMs": round(load_ms, 2),
        "avgEmbedMs": round(sum(latencies_ms) / len(latencies_ms), 2),
        "minEmbedMs": round(min(latencies_ms), 2),
        "maxEmbedMs": round(max(latencies_ms), 2),
        "count": len(embeddings_out),
        "items": embeddings_out,
    }
    OUT_PATH.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(
        f"PRECOMPUTE_OK count={payload['count']} avgEmbedMs={payload['avgEmbedMs']} "
        f"modelLoadMs={payload['modelLoadMs']} out={OUT_PATH}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
