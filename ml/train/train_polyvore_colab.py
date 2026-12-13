"""Two-stage Google Colab training script for OutfitTransformer (CP + CIR) on Polyvore.

Usage on Colab CLI (from WSL Ubuntu):
  Stage 1 (Smoke test ~3-5 min):
    python3 -u /content/train_polyvore_colab.py --stage smoke --work-dir /content/work
  Stage 2 (Full Polyvore):
    python3 -u /content/train_polyvore_colab.py --stage full --work-dir /content/work
"""

from __future__ import annotations

import argparse
import json
import random
import subprocess
import sys
import time
from pathlib import Path


def ensure_colab_packages() -> None:
    """Install required packages when running inside a fresh Colab VM."""
    required = {
        "open_clip": "open_clip_torch>=2.26.0",
        "datasets": "datasets>=2.20.0",
        "sklearn": "scikit-learn>=1.5.0",
        "onnx": "onnx>=1.16.0",
        "onnxruntime": "onnxruntime>=1.18.0",
    }
    missing = []
    for mod, pkg in required.items():
        try:
            __import__(mod)
        except ImportError:
            missing.append(pkg)
    if missing:
        print(f"[Setup] Installing missing packages: {missing}", flush=True)
        subprocess.check_call([sys.executable, "-m", "pip", "install", "-q", *missing])


ensure_colab_packages()

import numpy as np
import open_clip
import onnxruntime as ort
import torch
import torch.nn as nn
import torch.nn.functional as F
from datasets import load_dataset
from sklearn.metrics import roc_auc_score
from torch.utils.data import DataLoader, Dataset

EMBED_DIM = 768
MAX_OUTFIT_LEN = 16
CATEGORY_TO_ID: dict[str, int] = {
    "top": 0,
    "pants": 1,
    "skirt": 2,
    "dress": 3,
    "outerwear": 4,
    "shoes": 5,
    "accessory": 6,
    "unknown": 7,
}


def set_seed(seed: int = 42) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    torch.cuda.manual_seed_all(seed)


def map_polyvore_category(raw_cat: str) -> str:
    """Map fine-grained Polyvore categories into ClosetMind's 8 canonical categories."""
    c = (raw_cat or "").lower()
    if any(k in c for k in ("dress", "gown", "romper", "jumpsuit")):
        return "dress"
    if any(k in c for k in ("coat", "jacket", "blazer", "cardigan", "parka", "trench", "outerwear", "vest")):
        return "outerwear"
    if any(k in c for k in ("skirt", "mini", "midi", "maxi")):
        return "skirt"
    if any(k in c for k in ("pant", "jean", "trouser", "short", "legging", "chino", "denim")):
        return "pants"
    if any(k in c for k in ("shoe", "boot", "sneaker", "heel", "sandal", "loafer", "flat", "pump", "wedge")):
        return "shoes"
    if any(k in c for k in ("top", "shirt", "blouse", "tee", "t-shirt", "sweater", "knit", "hoodie", "polo", "cami", "tank")):
        return "top"
    if any(k in c for k in ("bag", "tote", "purse", "clutch", "hat", "sunglass", "scarf", "belt", "jewelry", "watch", "earring", "necklace")):
        return "accessory"
    return "unknown"


class _EncoderBlock(nn.Module):
    def __init__(self, d_model: int, nhead: int, dim_feedforward: int, dropout: float) -> None:
        super().__init__()
        self.nhead = nhead
        self.head_dim = d_model // nhead
        self.scale = self.head_dim ** -0.5

        self.norm1 = nn.LayerNorm(d_model)
        self.qkv = nn.Linear(d_model, d_model * 3)
        self.out_proj = nn.Linear(d_model, d_model)
        self.drop1 = nn.Dropout(dropout)

        self.norm2 = nn.LayerNorm(d_model)
        self.mlp = nn.Sequential(
            nn.Linear(d_model, dim_feedforward),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(dim_feedforward, d_model),
            nn.Dropout(dropout),
        )

    def forward(self, x: torch.Tensor, key_padding_bias: torch.Tensor) -> torch.Tensor:
        h = self.norm1(x)
        bsz, seq_len, d_model = h.shape
        qkv = self.qkv(h).view(bsz, seq_len, 3, self.nhead, self.head_dim).permute(2, 0, 3, 1, 4)
        q, k, v = qkv[0], qkv[1], qkv[2]
        scores = torch.matmul(q, k.transpose(-2, -1)) * self.scale + key_padding_bias
        probs = F.softmax(scores, dim=-1)
        attn_out = torch.matmul(probs, v).transpose(1, 2).contiguous().view(bsz, seq_len, d_model)
        x = x + self.drop1(self.out_proj(attn_out))
        x = x + self.mlp(self.norm2(x))
        return x


class OutfitTransformer(nn.Module):
    """Exact same architecture & state_dict keys as ml/fashion_core/model.py."""

    def __init__(
        self,
        embed_dim: int = EMBED_DIM,
        d_model: int = 512,
        nhead: int = 8,
        num_layers: int = 4,
        dim_feedforward: int = 1024,
        num_categories: int = len(CATEGORY_TO_ID),
        dropout: float = 0.1,
    ) -> None:
        super().__init__()
        self.embed_dim = embed_dim
        self.d_model = d_model
        self.item_proj = nn.Linear(embed_dim, d_model)
        self.input_norm = nn.LayerNorm(d_model)
        self.category_emb = nn.Embedding(num_categories, d_model)
        self.cp_token = nn.Parameter(torch.zeros(1, 1, d_model))
        self.cir_token = nn.Parameter(torch.zeros(1, 1, d_model))
        self.layers = nn.ModuleList(
            [_EncoderBlock(d_model, nhead, dim_feedforward, dropout) for _ in range(num_layers)]
        )
        self.out_norm = nn.LayerNorm(d_model)
        self.cp_head = nn.Linear(d_model, 1)
        self.cir_head = nn.Linear(d_model, embed_dim)

    def _encode_sequence(self, seq: torch.Tensor, full_mask: torch.Tensor) -> torch.Tensor:
        key_padding_bias = full_mask.to(seq.dtype).unsqueeze(1).unsqueeze(2) * (-1e4)
        h = seq
        for layer in self.layers:
            h = layer(h, key_padding_bias)
        return self.out_norm(h)

    def _encode_items(self, item_embs: torch.Tensor, item_cats: torch.Tensor) -> torch.Tensor:
        return self.input_norm(self.item_proj(item_embs)) + self.category_emb(item_cats)

    def forward_cp(self, item_embs: torch.Tensor, item_cats: torch.Tensor, padding_mask: torch.Tensor) -> torch.Tensor:
        bsz = item_embs.size(0)
        tokens = self._encode_items(item_embs, item_cats)
        seq = torch.cat([self.cp_token.expand(bsz, 1, self.d_model), tokens], dim=1)
        full_mask = torch.cat([torch.zeros((bsz, 1), dtype=torch.bool, device=padding_mask.device), padding_mask], dim=1)
        encoded = self._encode_sequence(seq, full_mask)
        return self.cp_head(encoded[:, 0, :]).squeeze(-1)

    def forward_cir(
        self,
        item_embs: torch.Tensor,
        item_cats: torch.Tensor,
        target_cat: torch.Tensor,
        padding_mask: torch.Tensor,
    ) -> torch.Tensor:
        bsz = item_embs.size(0)
        tokens = self._encode_items(item_embs, item_cats)
        cir = self.cir_token.expand(bsz, 1, self.d_model) + self.category_emb(target_cat).unsqueeze(1)
        seq = torch.cat([cir, tokens], dim=1)
        full_mask = torch.cat([torch.zeros((bsz, 1), dtype=torch.bool, device=padding_mask.device), padding_mask], dim=1)
        encoded = self._encode_sequence(seq, full_mask)
        return F.normalize(self.cir_head(encoded[:, 0, :]), p=2, dim=-1)


def build_set_index_map() -> dict[str, str]:
    """Map 'setId_index' -> 'itemId' across nondisjoint_default splits."""
    set_ds = load_dataset("owj0421/polyvore-outfits", "nondisjoint_default")
    mapping: dict[str, str] = {}
    for split_name in ("train", "validation", "test"):
        for row in set_ds[split_name]:
            sid = str(row["set_id"])
            for entry in row["items"]:
                mapping[f"{sid}_{entry['index']}"] = str(entry["item_id"])
    return mapping


class _PolyvorePrecomputeDataset(Dataset):
    def __init__(self, hf_subset, preprocess_val) -> None:
        self.ds = hf_subset
        self.preprocess_val = preprocess_val

    def __len__(self) -> int:
        return len(self.ds)

    def __getitem__(self, idx: int):
        row = self.ds[idx]
        iid = str(row["item_id"])
        img = row["image"].convert("RGB")
        cat_str = map_polyvore_category(str(row.get("category", "")))
        title = str(row.get("title") or row.get("url_name") or cat_str)
        text_prompt = f"{cat_str} {title}".strip()[:120]
        return iid, self.preprocess_val(img), text_prompt, CATEGORY_TO_ID.get(cat_str, 7)


def _precompute_collate(batch):
    ids, imgs, texts, cats = zip(*batch)
    return list(ids), torch.stack(imgs, dim=0), list(texts), list(cats)


def precompute_embeddings_if_needed(
    needed_item_ids: set[str],
    cache_dir: Path,
    device: torch.device,
    batch_size: int = 256,
) -> tuple[dict[str, torch.Tensor], dict[str, int]]:
    """Phase A: Filter Arrow column first, then batch-encode 75% Image + 25% Text via FashionSigLIP."""
    emb_file = cache_dir / "embeddings_fp16.pt"
    cat_file = cache_dir / "item_categories.json"

    existing_embs: dict[str, torch.Tensor] = torch.load(emb_file, map_location="cpu") if emb_file.exists() else {}
    existing_cats: dict[str, int] = json.loads(cat_file.read_text(encoding="utf-8")) if cat_file.exists() else {}

    missing_ids = needed_item_ids - set(existing_embs.keys())
    if not missing_ids:
        print(f"[Phase A] Reusing cached embeddings for all {len(needed_item_ids)} items.", flush=True)
        return existing_embs, existing_cats

    print(f"[Phase A] Loading owj0421/polyvore & filtering {len(missing_ids)} missing items...", flush=True)
    poly_items = load_dataset("owj0421/polyvore", split="data")
    all_ids = poly_items["item_id"]
    keep_indices = [i for i, iid in enumerate(all_ids) if str(iid) in missing_ids]
    subset = poly_items.select(keep_indices)
    print(f"[Phase A] Matched {len(subset)} rows in Arrow table. Loading Marqo-FashionSigLIP...", flush=True)

    model, _, preprocess_val = open_clip.create_model_and_transforms("hf-hub:Marqo/marqo-fashionSigLIP")
    tokenizer = open_clip.get_tokenizer("hf-hub:Marqo/marqo-fashionSigLIP")
    model = model.to(device).eval()

    loader = DataLoader(
        _PolyvorePrecomputeDataset(subset, preprocess_val),
        batch_size=batch_size,
        shuffle=False,
        num_workers=2,
        pin_memory=(device.type == "cuda"),
        collate_fn=_precompute_collate,
    )

    amp_dtype = torch.bfloat16 if (device.type == "cuda" and torch.cuda.is_bf16_supported()) else torch.float16
    for step_idx, (ids, imgs_t, texts, cats) in enumerate(loader, start=1):
        imgs_t = imgs_t.to(device, non_blocking=True)
        toks_t = tokenizer(texts).to(device)
        with torch.no_grad(), torch.amp.autocast(device_type=device.type, dtype=amp_dtype, enabled=(device.type == "cuda")):
            img_f = F.normalize(model.encode_image(imgs_t), p=2, dim=-1)
            txt_f = F.normalize(model.encode_text(toks_t), p=2, dim=-1)
            fused = F.normalize(0.75 * img_f + 0.25 * txt_f, p=2, dim=-1).half().cpu()
        for idx, iid in enumerate(ids):
            existing_embs[iid] = fused[idx]
            existing_cats[iid] = cats[idx]
        if step_idx % 40 == 0 or step_idx == len(loader):
            print(f"[Phase A] Batch {step_idx}/{len(loader)} | Total cached={len(existing_embs)}", flush=True)

    cache_dir.mkdir(parents=True, exist_ok=True)
    torch.save(existing_embs, emb_file)
    cat_file.write_text(json.dumps(existing_cats), encoding="utf-8")
    print(f"[Phase A] Saved {len(existing_embs)} item embeddings to {emb_file}", flush=True)
    return existing_embs, existing_cats


class CompatibilityDataset(Dataset):
    """Dataset for joint CP (binary compatibility) and CIR (masked-slot retrieval)."""

    def __init__(
        self,
        rows: list[tuple[list[str], int]],
        embs: dict[str, torch.Tensor],
        cats: dict[str, int],
        max_len: int = MAX_OUTFIT_LEN,
    ) -> None:
        self.samples: list[tuple[list[str], int]] = []
        for item_ids, label in rows:
            valid = [iid for iid in item_ids if iid in embs][:max_len]
            if len(valid) >= 2:
                self.samples.append((valid, label))
        self.embs = embs
        self.cats = cats
        self.max_len = max_len

    def __len__(self) -> int:
        return len(self.samples)

    def __getitem__(self, idx: int):
        item_ids, label = self.samples[idx]
        seq_embs = torch.zeros((self.max_len, EMBED_DIM), dtype=torch.float32)
        seq_cats = torch.zeros((self.max_len,), dtype=torch.long)
        mask = torch.ones((self.max_len,), dtype=torch.bool)
        for j, iid in enumerate(item_ids):
            seq_embs[j] = self.embs[iid].float()
            seq_cats[j] = self.cats.get(iid, 7)
            mask[j] = False
        return seq_embs, seq_cats, mask, torch.tensor(float(label), dtype=torch.float32), len(item_ids)


def evaluate_fitb(
    model: OutfitTransformer,
    fitb_rows: list[dict],
    set_map: dict[str, str],
    embs: dict[str, torch.Tensor],
    cats: dict[str, int],
    device: torch.device,
    max_len: int = MAX_OUTFIT_LEN,
) -> float:
    """Evaluate Fill-In-The-Blank accuracy using the CIR head."""
    model.eval()
    correct = 0
    total = 0
    with torch.no_grad():
        for row in fitb_rows:
            ctx_ids = [set_map.get(k) for k in row["items"]]
            ctx_ids = [i for i in ctx_ids if i and i in embs][:max_len]
            cand_ids = [set_map.get(k) for k in row["candidates"]]
            label_idx = int(row["label"])
            if len(ctx_ids) < 1 or any(c is None or c not in embs for c in cand_ids):
                continue

            target_cat_id = cats.get(cand_ids[label_idx], 7)
            seq_embs = torch.zeros((1, max_len, EMBED_DIM), dtype=torch.float32, device=device)
            seq_cats = torch.zeros((1, max_len), dtype=torch.long, device=device)
            mask = torch.ones((1, max_len), dtype=torch.bool, device=device)
            for j, iid in enumerate(ctx_ids):
                seq_embs[0, j] = embs[iid].float().to(device)
                seq_cats[0, j] = cats.get(iid, 7)
                mask[0, j] = False

            query = model.forward_cir(seq_embs, seq_cats, torch.tensor([target_cat_id], device=device), mask)
            cand_mat = torch.stack([embs[c].float() for c in cand_ids], dim=0).to(device)
            sims = torch.matmul(query, cand_mat.T).squeeze(0)
            pred = int(torch.argmax(sims).item())
            if pred == label_idx:
                correct += 1
            total += 1
    return correct / max(1, total)


def train_and_export(args: argparse.Namespace) -> None:
    set_seed(42)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"[Init] Device={device}, Stage={args.stage}", flush=True)

    work_dir = Path(args.work_dir)
    if Path("/content/drive/MyDrive").exists() and args.work_dir == "./colab_work":
        work_dir = Path("/content/drive/MyDrive/ClosetMind_AI")
    cache_dir = work_dir / "cache_shared"
    out_dir = work_dir / f"artifacts_{args.stage}"
    out_dir.mkdir(parents=True, exist_ok=True)

    set_map = build_set_index_map()
    cp_ds = load_dataset("owj0421/polyvore-outfits", "nondisjoint_compatibility")
    fitb_ds = load_dataset("owj0421/polyvore-outfits", "nondisjoint_fill_in_the_blank")

    def resolve_cp_rows(split: str, limit: int | None) -> list[tuple[list[str], int]]:
        if limit is None:
            rows = []
            for r in cp_ds[split]:
                mapped = [m for m in (set_map.get(k) for k in r["items"]) if m]
                if len(mapped) >= 2:
                    rows.append((mapped, int(r["label"])))
            return rows

        half = limit // 2
        pos_rows: list[tuple[list[str], int]] = []
        neg_rows: list[tuple[list[str], int]] = []
        for r in cp_ds[split]:
            lbl = int(r["label"])
            if lbl == 1 and len(pos_rows) >= half:
                continue
            if lbl == 0 and len(neg_rows) >= half:
                continue
            mapped = [m for m in (set_map.get(k) for k in r["items"]) if m]
            if len(mapped) >= 2:
                (pos_rows if lbl == 1 else neg_rows).append((mapped, lbl))
            if len(pos_rows) >= half and len(neg_rows) >= half:
                break
        combined = pos_rows + neg_rows
        random.shuffle(combined)
        return combined

    train_limit = 1000 if args.stage == "smoke" else None
    eval_limit = 300 if args.stage == "smoke" else None
    train_rows = resolve_cp_rows("train", train_limit)
    val_rows = resolve_cp_rows("validation", eval_limit)
    test_rows = resolve_cp_rows("test", eval_limit)
    fitb_val = list(fitb_ds["validation"])[:eval_limit] if eval_limit else list(fitb_ds["validation"])
    fitb_test = list(fitb_ds["test"])[:eval_limit] if eval_limit else list(fitb_ds["test"])

    needed_ids: set[str] = set()
    for items, _ in train_rows + val_rows + test_rows:
        needed_ids.update(items)
    for r in fitb_val + fitb_test:
        for k in r["items"] + r["candidates"]:
            if k in set_map:
                needed_ids.add(set_map[k])

    embs, cats = precompute_embeddings_if_needed(needed_ids, cache_dir, device)

    train_loader = DataLoader(CompatibilityDataset(train_rows, embs, cats), batch_size=128, shuffle=True)
    val_loader = DataLoader(CompatibilityDataset(val_rows, embs, cats), batch_size=256, shuffle=False)
    test_loader = DataLoader(CompatibilityDataset(test_rows, embs, cats), batch_size=256, shuffle=False)

    model = OutfitTransformer().to(device)
    epochs = 4 if args.stage == "smoke" else 15
    optimizer = torch.optim.AdamW(model.parameters(), lr=3e-4, weight_decay=1e-2)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=epochs)

    best_auc = 0.0
    best_pt = out_dir / "outfit_transformer_best.pt"
    t_start = time.time()

    for epoch in range(1, epochs + 1):
        model.train()
        total_loss = 0.0
        for seq_embs, seq_cats, mask, labels, lengths in train_loader:
            seq_embs = seq_embs.to(device)
            seq_cats = seq_cats.to(device)
            mask = mask.to(device)
            labels = labels.to(device)

            optimizer.zero_grad(set_to_none=True)
            cp_logits = model.forward_cp(seq_embs, seq_cats, mask)
            cp_loss = F.binary_cross_entropy_with_logits(cp_logits, labels)

            pos_idx = (labels > 0.5).nonzero(as_tuple=True)[0]
            cir_loss = torch.tensor(0.0, device=device)
            if len(pos_idx) >= 4:
                p_embs = seq_embs[pos_idx].clone()
                p_cats = seq_cats[pos_idx].clone()
                p_mask = mask[pos_idx].clone()
                p_lens = lengths[pos_idx.cpu()]
                targets = []
                target_cats = []
                for bi in range(len(pos_idx)):
                    drop_slot = random.randrange(int(p_lens[bi].item()))
                    targets.append(p_embs[bi, drop_slot].clone())
                    target_cats.append(p_cats[bi, drop_slot].clone())
                    p_embs[bi, drop_slot] = 0.0
                    p_mask[bi, drop_slot] = True
                target_stack = F.normalize(torch.stack(targets, dim=0), p=2, dim=-1)
                target_cat_t = torch.stack(target_cats, dim=0)
                queries = model.forward_cir(p_embs, p_cats, target_cat_t, p_mask)
                logits_cir = torch.matmul(queries, target_stack.T) / 0.07
                cir_loss = F.cross_entropy(logits_cir, torch.arange(len(pos_idx), device=device))

            loss = cp_loss + 0.5 * cir_loss
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            optimizer.step()
            total_loss += float(loss.item())

        scheduler.step()

        model.eval()
        val_preds, val_true = [], []
        with torch.no_grad():
            for seq_embs, seq_cats, mask, labels, _ in val_loader:
                logits = model.forward_cp(seq_embs.to(device), seq_cats.to(device), mask.to(device))
                val_preds.extend(torch.sigmoid(logits).cpu().numpy().tolist())
                val_true.extend(labels.numpy().tolist())
        val_auc = float(roc_auc_score(val_true, val_preds))
        val_fitb_acc = evaluate_fitb(model, fitb_val, set_map, embs, cats, device)
        print(
            f"Epoch {epoch}/{epochs} | loss={total_loss/max(1,len(train_loader)):.4f} "
            f"| val_auc={val_auc:.4f} | val_fitb_acc={val_fitb_acc:.4f}",
            flush=True,
        )

        if val_auc >= best_auc:
            best_auc = val_auc
            torch.save(
                {"model_state_dict": model.state_dict(), "val_auc": val_auc, "val_fitb_acc": val_fitb_acc},
                best_pt,
            )

    ckpt = torch.load(best_pt, map_location="cpu", weights_only=True)
    model_cpu = OutfitTransformer().eval()
    model_cpu.load_state_dict(ckpt["model_state_dict"])

    test_preds, test_true = [], []
    with torch.no_grad():
        for seq_embs, seq_cats, mask, labels, _ in test_loader:
            logits = model_cpu.forward_cp(seq_embs, seq_cats, mask)
            test_preds.extend(torch.sigmoid(logits).numpy().tolist())
            test_true.extend(labels.numpy().tolist())
    test_auc = float(roc_auc_score(test_true, test_preds))
    test_fitb_acc = evaluate_fitb(model_cpu, fitb_test, set_map, embs, cats, torch.device("cpu"))

    cp_onnx = out_dir / "outfit_transformer_cp.onnx"
    cir_onnx = out_dir / "outfit_transformer_cir.onnx"
    d_embs = torch.randn(2, 4, EMBED_DIM)
    d_cats = torch.tensor([[0, 1, 5, 4], [3, 5, 0, 0]], dtype=torch.long)
    d_mask = torch.tensor([[False, False, False, False], [False, False, True, True]], dtype=torch.bool)
    d_target = torch.tensor([4, 4], dtype=torch.long)

    class _CpWrap(nn.Module):
        def __init__(self, m): super().__init__(); self.m = m
        def forward(self, a, b, c): return self.m.forward_cp(a, b, c)

    class _CirWrap(nn.Module):
        def __init__(self, m): super().__init__(); self.m = m
        def forward(self, a, b, c, d): return self.m.forward_cir(a, b, c, d)

    torch.onnx.export(
        _CpWrap(model_cpu).eval(), (d_embs, d_cats, d_mask), str(cp_onnx), opset_version=17,
        input_names=["item_embs", "item_cats", "padding_mask"], output_names=["cp_logits"],
        dynamic_axes={"item_embs": {0: "batch", 1: "seq"}, "item_cats": {0: "batch", 1: "seq"}, "padding_mask": {0: "batch", 1: "seq"}, "cp_logits": {0: "batch"}},
        dynamo=False,
    )
    torch.onnx.export(
        _CirWrap(model_cpu).eval(), (d_embs, d_cats, d_target, d_mask), str(cir_onnx), opset_version=17,
        input_names=["item_embs", "item_cats", "target_cat", "padding_mask"], output_names=["cir_query"],
        dynamic_axes={"item_embs": {0: "batch", 1: "seq"}, "item_cats": {0: "batch", 1: "seq"}, "target_cat": {0: "batch"}, "padding_mask": {0: "batch", 1: "seq"}, "cir_query": {0: "batch"}},
        dynamo=False,
    )

    ort_cp = ort.InferenceSession(str(cp_onnx), providers=["CPUExecutionProvider"]).run(
        ["cp_logits"], {"item_embs": d_embs.numpy(), "item_cats": d_cats.numpy(), "padding_mask": d_mask.numpy()}
    )[0]
    ort_cir = ort.InferenceSession(str(cir_onnx), providers=["CPUExecutionProvider"]).run(
        ["cir_query"], {"item_embs": d_embs.numpy(), "item_cats": d_cats.numpy(), "target_cat": d_target.numpy(), "padding_mask": d_mask.numpy()}
    )[0]
    with torch.no_grad():
        pt_cp = model_cpu.forward_cp(d_embs, d_cats, d_mask).numpy()
        pt_cir = model_cpu.forward_cir(d_embs, d_cats, d_target, d_mask).numpy()
    assert np.allclose(pt_cp, ort_cp, atol=1e-4), "CP ONNX parity check failed!"
    assert np.allclose(pt_cir, ort_cir, atol=1e-4), "CIR ONNX parity check failed!"

    metrics = {
        "stage": args.stage,
        "train_samples": len(train_rows),
        "val_samples": len(val_rows),
        "test_samples": len(test_rows),
        "cached_items": len(embs),
        "elapsed_sec": round(time.time() - t_start, 2),
        "val_auc": round(float(ckpt["val_auc"]), 4),
        "test_auc": round(test_auc, 4),
        "val_fitb_acc": round(float(ckpt["val_fitb_acc"]), 4),
        "test_fitb_acc": round(test_fitb_acc, 4),
        "sizes_mb": {
            "best_pt": round(best_pt.stat().st_size / (1024 * 1024), 2),
            "cp_onnx": round(cp_onnx.stat().st_size / (1024 * 1024), 2),
            "cir_onnx": round(cir_onnx.stat().st_size / (1024 * 1024), 2),
        },
        "artifacts": [str(best_pt), str(cp_onnx), str(cir_onnx)],
    }
    (out_dir / "metrics.json").write_text(json.dumps(metrics, indent=2), encoding="utf-8")
    print("[Done]", json.dumps(metrics, indent=2), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--stage", choices=["smoke", "full"], default="smoke")
    parser.add_argument("--work-dir", default="./colab_work")
    train_and_export(parser.parse_args())
