#!/usr/bin/env python3
"""Generate ACME_Travel_Expense_Policy_2026.pdf: a SYNTHETIC company policy, the
Team Assistant's knowledge base for the "Swap the model, keep the app" demo.
Everything is invented. Pure standard library: writes
a small text PDF with the built-in Helvetica fonts, so Open WebUI's PDF loader
extracts the text cleanly.

Usage: python3 -I data/make_policy.py [output.pdf]
"""

import sys
import textwrap
from pathlib import Path

TITLE = "TRAVEL AND EXPENSE POLICY 2026"
BANNER = "ACME CORPORATION - INTERNAL - SYNTHETIC DOCUMENT FOR DEMONSTRATION ONLY"

SECTIONS = [
    ("", [
        "Policy owner: Group Finance (finance-policies@acme-spa-demo.it). Version 4.2, effective "
        "1 January 2026. Applies to all ACME Corporation employees and contractors travelling on "
        "company business.",
    ]),
    ("1. Booking", [
        "1.1 All travel is booked through the ACME travel portal at least 14 days in advance. "
        "Bookings made later than 7 days before departure need approval from the cost-centre manager.",
        "1.2 Flights: economy class for flights under 6 hours; premium economy for longer flights; "
        "business class only for flights over 9 hours with VP approval.",
        "1.3 Rail is mandatory for trips under 4 hours by train (e.g. Milan-Zurich, Munich-Vienna).",
    ]),
    ("2. Hotels: nightly limits (taxes included)", [
        "2.1 Munich: EUR 180. Milan: EUR 160. Paris: EUR 210. London: GBP 220. Madrid: EUR 150. "
        "Vienna: EUR 150. Warsaw: EUR 120. Any other city: EUR 140.",
        "2.2 During trade fairs (e.g. Oktoberfest period in Munich, Salone del Mobile in Milan) "
        "the limit increases by 30%, booked through the portal only.",
        "2.3 Stays longer than 5 nights must use the corporate apartment programme where available.",
    ]),
    ("3. Meals and per diem", [
        "3.1 Daily meal allowance: EUR 60 in Western Europe, EUR 45 elsewhere in Europe, "
        "USD 75 in North America. Alcohol is not reimbursed.",
        "3.2 Client dinners: up to EUR 90 per person, with the names of attendees on the claim.",
    ]),
    ("4. Approval thresholds", [
        "4.1 Trips up to EUR 2,000: line manager. EUR 2,000 to 10,000: department head. "
        "Above EUR 10,000 or any trip outside Europe: VP and Group Finance.",
        "4.2 Conferences: registration fees above EUR 1,500 require HR learning-budget approval.",
    ]),
    ("5. Expense claims", [
        "5.1 Claims are submitted in the expense tool within 30 days of return, with itemised receipts. "
        "Claims older than 90 days are not reimbursed.",
        "5.2 Lost receipts: a signed declaration is accepted up to EUR 50 per item, twice a year.",
        "5.3 Reimbursement is paid with the next monthly payroll.",
    ]),
    ("6. Sustainability", [
        "6.1 Teams should prefer video calls for meetings under 2 hours. Each department reports "
        "travel CO2 quarterly; the 2026 target is a 15% reduction versus 2024.",
    ]),
]

PAGE_W, PAGE_H, MARGIN = 595, 842, 64  # A4 points
LINE, WRAP = 15, 88


def esc(s: str) -> str:
    return s.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")


def layout():
    """Returns a list of pages, each a list of (font, size, y, text)."""
    pages, cur, y = [], [], PAGE_H - MARGIN

    def new_page():
        nonlocal cur, y
        if cur:
            pages.append(cur)
        cur, y = [], PAGE_H - MARGIN
        cur.append(("F1", 7, PAGE_H - 30, BANNER))

    def put(font, size, text, gap=LINE):
        nonlocal y
        if y < MARGIN + gap:
            new_page()
        cur.append((font, size, y, text))
        y -= gap

    new_page()
    put("F2", 16, TITLE, 26)
    put("F1", 10, "ACME Corporation - Group Finance - applies to all employees", 26)
    for heading, paras in SECTIONS:
        if heading:
            y -= 6
            put("F2", 11, heading, 18)
        for p in paras:
            for ln in textwrap.wrap(p, WRAP):
                put("F1", 10, ln)
            y -= 6
    pages.append(cur)
    return pages


def build_pdf(pages) -> bytes:
    objs = []  # 1-based object bodies

    def add(body: bytes) -> int:
        objs.append(body)
        return len(objs)

    f1 = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
    f2 = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")
    pages_id = len(objs) + 1 + 2 * len(pages) + 1  # reserved after page objects
    page_ids = []
    total = len(pages)
    for n, items in enumerate(pages, 1):
        ops = []
        for font, size, y, text in items:
            ops.append(f"BT /{font} {size} Tf {MARGIN} {y} Td ({esc(text)}) Tj ET")
        ops.append(f"BT /F1 8 Tf {PAGE_W - MARGIN - 40} 30 Td (Page {n} of {total}) Tj ET")
        stream = "\n".join(ops).encode("latin-1")
        content = add(b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream")
        page_ids.append(add(
            (f"<< /Type /Page /Parent {pages_id} 0 R /MediaBox [0 0 {PAGE_W} {PAGE_H}] "
             f"/Resources << /Font << /F1 {f1} 0 R /F2 {f2} 0 R >> >> /Contents {content} 0 R >>").encode()
        ))
    info = add(b"<< /Title (ACME Travel and Expense Policy 2026 - SYNTHETIC) /Author (SKO demo) >>")
    kids = " ".join(f"{i} 0 R" for i in page_ids)
    assert add(f"<< /Type /Pages /Kids [{kids}] /Count {len(page_ids)} >>".encode()) == pages_id
    catalog = add(f"<< /Type /Catalog /Pages {pages_id} 0 R >>".encode())

    out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = []
    for i, body in enumerate(objs, 1):
        offsets.append(len(out))
        out += f"{i} 0 obj\n".encode() + body + b"\nendobj\n"
    xref = len(out)
    out += f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode()
    for off in offsets:
        out += f"{off:010d} 00000 n \n".encode()
    out += (f"trailer\n<< /Size {len(objs) + 1} /Root {catalog} 0 R /Info {info} 0 R >>\n"
            f"startxref\n{xref}\n%%EOF\n").encode()
    return bytes(out)


if __name__ == "__main__":
    dest = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).with_name("ACME_Travel_Expense_Policy_2026.pdf")
    dest.write_bytes(build_pdf(layout()))
    print(f"wrote {dest}")
