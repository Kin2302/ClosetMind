"""Render full_benchmark_3way.json into an offline, photo-rich HTML comparison report."""

from __future__ import annotations

import html
import json
from pathlib import Path


def esc(val: object) -> str:
    return html.escape(str(val if val is not None else ""))


def render_garment_chips(items: list[dict], img_base: str) -> str:
    if not items:
        return '<div class="muted" style="font-size:12px;">Không có bộ đồ trả về.</div>'
    chips = []
    for it in items:
        img = esc(it.get("imgFile", "top_white_tee.jpg"))
        name = esc(it.get("name", it.get("id", "?")))
        cat = esc(it.get("cat", ""))
        chips.append(
            f'<div class="g-chip">'
            f'<img src="{img_base}{img}" alt="{name}" onerror="this.style.opacity=0.2" />'
            f'<div style="min-width:0;">'
            f'<div class="g-name">{name}</div>'
            f'<div class="g-cat">{cat}</div>'
            f'</div></div>'
        )
    return f'<div class="g-grid">{"".join(chips)}</div>'


def render_col_card(title: str, col_data: dict, img_base: str) -> str:
    passed = col_data.get("passed", False)
    err = col_data.get("error")
    status_cls = "badge-ok" if passed else "badge-err"
    status_lbl = "✓ ĐẠT" if passed else "✕ LỖI / VI PHẠM"
    lat = col_data.get("latencyMs", 0)
    tok_in = col_data.get("promptTokens", 0)
    tok_out = col_data.get("completionTokens", 0)
    hallu = col_data.get("hallucinatedIds", [])

    checks_html = "".join(
        f'<span class="chk {"chk-ok" if c["ok"] else "chk-err"}">{"✓" if c["ok"] else "✕"} {esc(c["label"])}</span>'
        for c in col_data.get("checks", [])
    )

    outfits = col_data.get("outfits", [])
    outfits_html = ""
    for idx, o in enumerate(outfits[:3], start=1):
        label = esc(o.get("label") or f"Bộ #{idx}")
        score_str = f' · {o["scorePct"]}%' if o.get("scorePct") is not None else ""
        outfits_html += (
            f'<div class="outfit-box">'
            f'<div class="outfit-head"><strong>{label}{score_str}</strong></div>'
            f'{render_garment_chips(o.get("items", []), img_base)}'
            f'</div>'
        )
    if len(outfits) > 3:
        outfits_html += f'<div class="muted" style="font-size:12px;">... và {len(outfits) - 3} ngày khác trong lịch (xem chi tiết ở JSON).</div>'

    cir_note = ""
    if col_data.get("cirAlert"):
        cir_note = f'<div class="note-warn"><strong>CIR báo thiếu đồ:</strong> {esc(col_data["cirAlert"])}</div>'
    if col_data.get("softRelaxNote"):
        cir_note += f'<div class="note-warn"><strong>Nới mềm:</strong> {esc(col_data["softRelaxNote"])}</div>'
    if hallu:
        cir_note += f'<div class="note-err"><strong>Bịa mã đồ không có trong tủ:</strong> {esc(", ".join(hallu))}</div>'
    if err:
        cir_note += f'<div class="note-err"><strong>Lỗi thực thi:</strong> {esc(err)}</div>'

    raw_json = esc(json.dumps(col_data.get("rawSample", {}), ensure_ascii=False, indent=2))
    return f"""
    <div class="col-card">
      <div class="col-head">
        <strong>{esc(title)}</strong>
        <span class="badge {status_cls}">{status_lbl}</span>
      </div>
      <div class="col-meta tabular">
        <span>⏱ <strong>{lat:.0f} ms</strong></span>
        <span>🔤 Token: <strong>{tok_in + tok_out:,}</strong> ({tok_in:,} vào / {tok_out:,} ra)</span>
      </div>
      <div class="checks-wrap">{checks_html}</div>
      {cir_note}
      <div class="outfits-wrap">{outfits_html}</div>
      <details class="raw-det">
        <summary>Soi JSON đầu ra thực tế</summary>
        <pre>{raw_json}</pre>
      </details>
    </div>
    """


def render_html_report(report: dict, out_path: Path) -> None:
    img_base = "../apps/closetmind_web/public/assets/sample_garments/"
    summary = report["summary"]
    nfr = report["nonFunctional"]
    cases = report["cases"]

    # Summary cards
    cols_meta = [
        ("new_ai", "Lõi AI mới (ONNX + FashionSigLIP)", "badge-ok"),
        ("pure_llm", f"LLM thuần ({summary['pureLlmProvider']})", "badge-warn"),
        ("dotnet_live", "Backend .NET 10 hiện hành", "badge-info"),
    ]
    kpi_html = ""
    for key, label, cls in cols_meta:
        s = summary[key]
        kpi_html += f"""
        <div class="kpi-card">
          <div style="display:flex; justify-content:space-between; align-items:center; gap:8px;">
            <strong>{esc(label)}</strong>
            <span class="badge {cls}">{s['passed']}/{s['total']} Đạt</span>
          </div>
          <div class="kpi-nums tabular">
            <div><span class="muted">Tốc độ TB:</span> <strong>{s['avgMs']:.0f} ms</strong></div>
            <div><span class="muted">p95:</span> <strong>{s['p95Ms']:.0f} ms</strong></div>
            <div><span class="muted">Bịa mã đồ:</span> <strong>{s['hallucinationCases']} ca</strong></div>
            <div><span class="muted">Token TB/lượt:</span> <strong>{s['avgTokens']:,}</strong></div>
          </div>
        </div>
        """

    # Cases HTML
    cases_html = ""
    for c in cases:
        cases_html += f"""
        <article class="case-block" data-group="{esc(c['group'])}">
          <div class="case-head">
            <div>
              <span class="badge badge-info">{esc(c['id'])}</span>
              <h3 style="display:inline; margin-left:8px;">{esc(c['title'])}</h3>
            </div>
            <span class="muted" style="font-size:12.5px;">{esc(c['subtitle'])}</span>
          </div>
          <div class="three-cols">
            {render_col_card("1. Lõi AI mới (ONNX + SigLIP)", c["columns"]["new_ai"], img_base)}
            {render_col_card("2. LLM thuần (gọi thẳng)", c["columns"]["pure_llm"], img_base)}
            {render_col_card("3. Backend .NET 10 hiện hành", c["columns"]["dotnet_live"], img_base)}
          </div>
        </article>
        """

    # Latency bars
    lat_rows = nfr["latencyComparison"]
    max_p95 = max((r["p95Ms"] for r in lat_rows), default=1.0) or 1.0
    lat_bars_html = ""
    for r in lat_rows:
        w = max(2, min(100, round((r["p95Ms"] / max_p95) * 100)))
        lat_bars_html += f"""
        <tr>
          <td><strong>{esc(r['label'])}</strong></td>
          <td class="tabular">{r['p50Ms']:.1f} ms</td>
          <td class="tabular"><strong>{r['p95Ms']:.1f} ms</strong></td>
          <td class="tabular">{r['p99Ms']:.1f} ms</td>
          <td style="width:240px;"><div class="bar-track"><div class="bar-fill" style="width:{w}%;"></div></div></td>
        </tr>
        """

    # Concurrency table
    conc_rows_html = ""
    for r in nfr["concurrencyNewAi"]:
        conc_rows_html += f"""
        <tr>
          <td class="tabular"><strong>{r['users']} người</strong></td>
          <td class="tabular">{r['successRatePct']:.0f}% ({r['okCount']}/{r['users']})</td>
          <td class="tabular">{r['totalWallMs']:.0f} ms</td>
          <td class="tabular"><strong>{r['throughputRps']:.1f} req/s</strong></td>
          <td class="tabular">{r['p50Ms']:.1f} ms</td>
          <td class="tabular">{r['p95Ms']:.1f} ms</td>
          <td class="tabular">{r['ramMb']:.1f} MB</td>
        </tr>
        """

    llm_conc_html = ""
    for r in nfr["concurrencyLlmWave"]:
        llm_conc_html += f"""
        <tr>
          <td><strong>{esc(r['target'])}</strong></td>
          <td class="tabular">{r['users']} người</td>
          <td class="tabular">{r['successRatePct']:.0f}% ({r['okCount']}/{r['users']})</td>
          <td class="tabular">{r['totalWallMs']:.0f} ms</td>
          <td class="tabular">{r['p50Ms']:.1f} ms</td>
          <td class="tabular">{r['p95Ms']:.1f} ms</td>
          <td class="muted">{esc(r['notes'])}</td>
        </tr>
        """

    # Cost projection table
    cost_html = ""
    for r in nfr["costProjection"]:
        cost_html += f"""
        <tr>
          <td><strong>{esc(r['architecture'])}</strong></td>
          <td class="tabular">{r['tokensPerReq']:,}</td>
          <td class="tabular">{r['payloadKb']:.1f} KB</td>
          <td class="tabular">{esc(r['cost1k'])}</td>
          <td class="tabular">{esc(r['cost10k'])}</td>
          <td class="tabular"><strong>{esc(r['cost100k'])}</strong></td>
        </tr>
        """

    html_doc = f"""<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>ClosetMind v2 — So Sánh Đối Đầu 3 Cột &amp; Đo Phi Chức Năng</title>
  <style>
    :root {{
      --bg: #F8F5F0; --surface: #FFFFFF; --surface-alt: #F2EDE4;
      --border: #E6DFD3; --border-strong: #D6CFC2; --text: #1C1917; --muted: #57534E;
      --accent: #B45309; --ok-bg: #DCFCE7; --ok-text: #166534; --ok-bd: #22C55E;
      --err-bg: #FEE2E2; --err-text: #991B1B; --err-bd: #EF4444;
      --warn-bg: #FEF3C7; --warn-text: #92400E; --warn-bd: #F59E0B;
      --info-bg: #DBEAFE; --info-text: #1E40AF;
    }}
    * {{ box-sizing: border-box; }}
    body {{ margin: 0; background: var(--bg); color: var(--text); font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif; font-size: 14px; line-height: 1.5; }}
    .wrap {{ max-width: 1480px; margin: 0 auto; padding: 20px; display: flex; flex-direction: column; gap: 22px; }}
    .card {{ background: var(--surface); border: 1px solid var(--border); border-radius: 14px; padding: 18px 20px; }}
    .muted {{ color: var(--muted); }}
    .tabular {{ font-variant-numeric: tabular-nums; }}
    h1, h2, h3 {{ margin: 0; line-height: 1.3; }}
    h1 {{ font-size: 20px; }} h2 {{ font-size: 17px; margin-bottom: 12px; }} h3 {{ font-size: 15px; }}
    .nav-pills {{ display: flex; flex-wrap: wrap; gap: 8px; margin-top: 10px; }}
    .nav-pill, button {{ padding: 8px 14px; border-radius: 9px; border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); font-weight: 600; font-size: 13px; text-decoration: none; cursor: pointer; }}
    .nav-pill:hover, button:hover {{ background: var(--surface-alt); }}
    button.active {{ background: var(--accent); border-color: var(--accent); color: #FFF; }}
    .kpi-grid {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 14px; }}
    .kpi-card {{ background: var(--surface-alt); border: 1px solid var(--border); border-radius: 12px; padding: 14px 16px; display: flex; flex-direction: column; gap: 10px; }}
    .kpi-nums {{ display: grid; grid-template-columns: repeat(2, 1fr); gap: 6px 12px; font-size: 13px; }}
    .badge {{ display: inline-block; padding: 2px 8px; border-radius: 999px; font-size: 11.5px; font-weight: 700; white-space: nowrap; }}
    .badge-ok {{ background: var(--ok-bg); color: var(--ok-text); border: 1px solid var(--ok-bd); }}
    .badge-err {{ background: var(--err-bg); color: var(--err-text); border: 1px solid var(--err-bd); }}
    .badge-warn {{ background: var(--warn-bg); color: var(--warn-text); border: 1px solid var(--warn-bd); }}
    .badge-info {{ background: var(--info-bg); color: var(--info-text); }}
    .case-block {{ background: var(--surface); border: 1px solid var(--border); border-radius: 14px; padding: 16px 18px; display: flex; flex-direction: column; gap: 14px; }}
    .case-head {{ display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 8px; padding-bottom: 10px; border-bottom: 1px solid var(--border); }}
    .three-cols {{ display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 12px; }}
    @media (max-width: 1120px) {{ .three-cols {{ grid-template-columns: 1fr; }} }}
    .col-card {{ background: #FCFBF9; border: 1px solid var(--border-strong); border-radius: 10px; padding: 12px; display: flex; flex-direction: column; gap: 10px; min-width: 0; }}
    .col-head {{ display: flex; justify-content: space-between; align-items: center; gap: 8px; }}
    .col-meta {{ display: flex; flex-wrap: wrap; gap: 12px; font-size: 12.5px; color: var(--muted); }}
    .checks-wrap {{ display: flex; flex-wrap: wrap; gap: 5px; }}
    .chk {{ font-size: 11.5px; font-weight: 600; padding: 2px 7px; border-radius: 6px; }}
    .chk-ok {{ background: var(--ok-bg); color: var(--ok-text); }}
    .chk-err {{ background: var(--err-bg); color: var(--err-text); }}
    .note-warn {{ background: var(--warn-bg); border: 1px solid var(--warn-bd); color: var(--warn-text); padding: 7px 10px; border-radius: 8px; font-size: 12px; }}
    .note-err {{ background: var(--err-bg); border: 1px solid var(--err-bd); color: var(--err-text); padding: 7px 10px; border-radius: 8px; font-size: 12px; }}
    .outfits-wrap {{ display: flex; flex-direction: column; gap: 8px; }}
    .outfit-box {{ background: var(--surface); border: 1px solid var(--border); border-radius: 8px; padding: 8px; display: flex; flex-direction: column; gap: 6px; }}
    .outfit-head {{ font-size: 12px; color: var(--accent); }}
    .g-grid {{ display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 6px; }}
    .g-chip {{ display: flex; align-items: center; gap: 6px; padding: 4px; border: 1px solid var(--border); border-radius: 6px; min-width: 0; background: #FFF; }}
    .g-chip img {{ width: 34px; height: 34px; border-radius: 5px; object-fit: cover; flex-shrink: 0; background: #F2EDE4; }}
    .g-name {{ font-size: 11.5px; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }}
    .g-cat {{ font-size: 10.5px; color: var(--muted); }}
    details.raw-det summary {{ cursor: pointer; font-size: 12px; font-weight: 600; color: var(--accent); }}
    details.raw-det pre {{ margin: 6px 0 0; padding: 10px; background: #1C1917; color: #F5F5F4; border-radius: 8px; font-size: 11px; overflow-x: auto; max-height: 220px; }}
    table.tbl {{ width: 100%; border-collapse: collapse; font-size: 13px; }}
    table.tbl th, table.tbl td {{ padding: 9px 10px; border-bottom: 1px solid var(--border); text-align: left; }}
    table.tbl th {{ background: var(--surface-alt); font-size: 11.5px; text-transform: uppercase; color: var(--muted); }}
    .bar-track {{ height: 10px; background: var(--surface-alt); border-radius: 999px; overflow: hidden; border: 1px solid var(--border); }}
    .bar-fill {{ height: 100%; background: var(--accent); }}
  </style>
</head>
<body>
  <div class="wrap">
    <header class="card">
      <div style="display:flex; flex-wrap:wrap; justify-content:space-between; align-items:center; gap:10px;">
        <div>
          <span class="badge badge-info">ClosetMind v2 · Báo Cáo Thực Nghiệm</span>
          <h1 style="margin-top:6px;">Đối Đầu 3 Cột: Lõi AI Mới (ONNX + FashionSigLIP) vs LLM Thuần vs .NET 10 Hiện Hành</h1>
        </div>
        <div class="muted" style="font-size:12.5px;">Thời gian đo: {esc(report['generatedAt'])} · Ảnh thật 29 món</div>
      </div>
      <div class="nav-pills">
        <a class="nav-pill" href="#sec-overview">1. Tổng quan</a>
        <a class="nav-pill" href="#sec-cases">2. 10 Use Case (có ảnh thật)</a>
        <a class="nav-pill" href="#sec-nfr">3. Tốc độ · Nhiều người · RAM · Chi phí</a>
      </div>
    </header>

    <section id="sec-overview" class="card">
      <h2>1. Bảng chấm điểm tổng quan (10 bài test chức năng)</h2>
      <div class="kpi-grid">{kpi_html}</div>
    </section>

    <section id="sec-cases" style="display:flex; flex-direction:column; gap:14px;">
      <div class="card" style="display:flex; flex-wrap:wrap; justify-content:space-between; align-items:center; gap:10px;">
        <h2 style="margin:0;">2. Chi tiết 10 bài test Use Case (3 cột song song + ảnh đồ thật)</h2>
        <div style="display:flex; flex-wrap:wrap; gap:6px;">
          <button type="button" class="flt active" data-flt="all">Tất cả (10)</button>
          <button type="button" class="flt" data-flt="quick">Phối nhanh (6)</button>
          <button type="button" class="flt" data-flt="weekly">Lịch tuần (1)</button>
          <button type="button" class="flt" data-flt="travel">Du lịch (2)</button>
          <button type="button" class="flt" data-flt="scale">Tủ đông 100 món (1)</button>
        </div>
      </div>
      {cases_html}
    </section>

    <section id="sec-nfr" class="card" style="display:flex; flex-direction:column; gap:18px;">
      <div>
        <h2>3. Đo kiểm Phi chức năng (Tốc độ · Chịu tải đồng thời · RAM · Chi phí)</h2>
        <p class="muted" style="margin:0; font-size:13px;">Tốc độ quét 1 món đồ mới qua <strong>Marqo-FashionSigLIP</strong> trên CPU (chỉ làm 1 lần lúc thêm đồ): <strong>{nfr['siglipEmbedAvgMs']:.1f} ms/ảnh</strong>.</p>
      </div>

      <div>
        <h3>3.1 So sánh tốc độ phản hồi (p50 / p95 / p99)</h3>
        <table class="tbl" style="margin-top:8px;">
          <thead><tr><th>Hệ thống &amp; Quy mô</th><th>p50</th><th>p95</th><th>p99</th><th>Biểu đồ p95</th></tr></thead>
          <tbody>{lat_bars_html}</tbody>
        </table>
      </div>

      <div>
        <h3>3.2 Chịu tải nhiều người bấm cùng lúc trên Lõi AI mới (1 → 50 người đồng thời)</h3>
        <table class="tbl" style="margin-top:8px;">
          <thead><tr><th>Số người cùng lúc</th><th>Thành công</th><th>Tổng thời gian</th><th>Thông lượng</th><th>p50</th><th>p95</th><th>RAM Server</th></tr></thead>
          <tbody>{conc_rows_html}</tbody>
        </table>
      </div>

      <div>
        <h3>3.3 Chịu tải đợt nhẹ 5 người bấm cùng lúc trên LLM thật &amp; .NET 10</h3>
        <table class="tbl" style="margin-top:8px;">
          <thead><tr><th>Hệ thống</th><th>Số người</th><th>Thành công</th><th>Tổng thời gian</th><th>p50</th><th>p95</th><th>Ghi chú thực tế</th></tr></thead>
          <tbody>{llm_conc_html}</tbody>
        </table>
      </div>

      <div>
        <h3>3.4 Phóng chiếu Chi phí &amp; Băng thông theo quy mô (1.000 / 10.000 / 100.000 lượt/tháng)</h3>
        <table class="tbl" style="margin-top:8px;">
          <thead><tr><th>Kiến trúc</th><th>Token / lượt</th><th>Gói gửi / lượt</th><th>1.000 lượt/tháng</th><th>10.000 lượt/tháng</th><th>100.000 lượt/tháng</th></tr></thead>
          <tbody>{cost_html}</tbody>
        </table>
      </div>
    </section>
  </div>

  <script>
    document.querySelectorAll('.flt').forEach(btn => {{
      btn.addEventListener('click', () => {{
        document.querySelectorAll('.flt').forEach(b => b.classList.remove('active'));
        btn.classList.add('active');
        const g = btn.dataset.flt;
        document.querySelectorAll('.case-block').forEach(el => {{
          el.style.display = (g === 'all' || el.dataset.group === g) ? 'flex' : 'none';
        }});
      }});
    }});
  </script>
</body>
</html>
"""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(html_doc, encoding="utf-8")
