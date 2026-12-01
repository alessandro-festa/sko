#!/usr/bin/env python3
"""Generate ACME_MA_Contract_CONFIDENTIAL.pdf: a SYNTHETIC M&A contract for the
private-assistant demo. Every name, company, number and account is invented
(the IBAN is the standard published test IBAN). Pure standard library: writes
a small text PDF with the built-in Helvetica fonts, so Open WebUI's PDF loader
extracts the text cleanly.

Usage: python3 -I data/make_contract.py [output.pdf]
"""

import sys
import textwrap
from pathlib import Path

TITLE = "SHARE PURCHASE AGREEMENT"
BANNER = "STRICTLY CONFIDENTIAL - SYNTHETIC DOCUMENT FOR DEMONSTRATION ONLY"

SECTIONS = [
    ("", [
        "This Share Purchase Agreement (the \"Agreement\") is entered into on 3 March 2026 between "
        "ACME Corporation S.p.A., Via Torino 21, 20123 Milan, Italy (the \"Buyer\"), and the "
        "shareholders of Northwind Robotics GmbH, Leopoldstrasse 88, 80802 Munich, Germany "
        "(the \"Company\"), represented by Markus Weber (the \"Seller Representative\").",
        "Project code name: BLUE HERON. Internal reference: ACME-LEGAL-2026-0147.",
    ]),
    ("1. Purchase price", [
        "1.1 The Buyer shall acquire 100% of the issued share capital of the Company for a base "
        "purchase price of EUR 182,000,000 (one hundred eighty-two million euros), subject to the "
        "adjustments in clause 1.3.",
        "1.2 EUR 18,200,000 (10% of the base price) shall be paid into the escrow account held with "
        "Bayerische Treuhandbank AG, IBAN DE89 3704 0044 0532 0130 00, BIC COBADEFFXXX, account "
        "holder: Northwind Escrow Trust, for a period of 24 months after Closing.",
        "1.3 The purchase price is adjusted euro-for-euro for net debt and working capital "
        "against the reference accounts dated 31 December 2025.",
    ]),
    ("2. Conditions and closing", [
        "2.1 Closing is conditional on (a) clearance by the German Federal Cartel Office, (b) "
        "approval of the Buyer's board, and (c) no Material Adverse Change.",
        "2.2 The long-stop date is 30 September 2026. Closing shall occur on the tenth business "
        "day after the last condition is satisfied.",
    ]),
    ("3. Termination and penalties", [
        "3.1 Break fee. If the Seller terminates this Agreement to accept a competing offer, or "
        "breaches the exclusivity undertaking in clause 5, the Seller shall pay the Buyer a "
        "break fee of EUR 4,500,000 (four million five hundred thousand euros) within 15 business "
        "days of termination.",
        "3.2 Reverse break fee. If Closing fails to occur by the long-stop date because the Buyer "
        "fails to obtain financing or board approval, the Buyer shall pay the Seller a reverse "
        "break fee of EUR 2,250,000 (two million two hundred fifty thousand euros).",
        "3.3 Late payment of any fee accrues interest at 8% per year above the ECB base rate.",
        "3.4 The fees in this clause are the sole and exclusive remedy for the events described, "
        "except in case of fraud or wilful misconduct.",
    ]),
    ("4. Warranties and indemnities", [
        "4.1 The Seller warrants the accuracy of the data room as of 14 February 2026. The "
        "aggregate liability for warranty claims is capped at 15% of the purchase price.",
        "4.2 A specific indemnity of up to EUR 6,000,000 covers the pending patent dispute "
        "Northwind v. Kestrel Automation Ltd (Munich Regional Court, case 7 O 1123/25).",
    ]),
    ("5. Exclusivity and confidentiality", [
        "5.1 Until the long-stop date the Seller shall not solicit or negotiate any competing offer.",
        "5.2 The existence and terms of this Agreement are confidential. Personal data of "
        "employees disclosed in the data room is processed under the GDPR and must not leave "
        "the Buyer's infrastructure.",
    ]),
    ("6. Key people", [
        "6.1 Retention: Markus Weber (CEO, Company) and Dr. Lena Hoffmann (CTO, Company) commit to "
        "remain for 24 months after Closing; retention bonus pool EUR 3,000,000.",
        "6.2 Contacts for notices: Jane Doe, Chief Financial Officer, ACME Corporation, "
        "jane.doe@acme-spa-demo.it, +39 02 5550 1234; Markus Weber, "
        "m.weber@northwind-demo.de, +49 89 5550 9876.",
    ]),
    ("7. Governing law", [
        "7.1 This Agreement is governed by German law. Disputes are settled by arbitration under "
        "the DIS Rules, seat Munich, language English.",
    ]),
    ("Signatures", [
        "For the Buyer, ACME Corporation S.p.A.: Jane Doe, Chief Financial Officer, signed in Milan "
        "on 3 March 2026.",
        "For the Seller: Markus Weber, Seller Representative and CEO of Northwind Robotics GmbH, "
        "signed in Munich on 3 March 2026.",
        "Witness: Avv. Paolo Ricci, Studio Legale Ricci & Partners, Milan.",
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
    put("F1", 10, "between ACME Corporation S.p.A. and the shareholders of Northwind Robotics GmbH", 26)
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
    info = add(b"<< /Title (Share Purchase Agreement - Project BLUE HERON - SYNTHETIC) /Author (SKO demo) >>")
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
    dest = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).with_name("ACME_MA_Contract_CONFIDENTIAL.pdf")
    dest.write_bytes(build_pdf(layout()))
    print(f"wrote {dest}")
