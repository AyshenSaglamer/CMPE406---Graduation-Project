"""Builds a corpus of synthetic lab reports for measuring lab OCR accuracy.

Each layout is a fake report (no real lab, no real patient) with known values.
It is drawn as a clean scan, as a phone photo (tilt, perspective, shadow,
blur, noise, JPEG) and at low resolution; two layouts are also written as a
scanned PDF. truth.json maps every file to the values the parser should find.

    python tool/lab_ocr/make_corpus.py <out_dir>

The images are not kept in Git (team rule: photos stay outside Git); the OCR
text they give is kept in test/fixtures/lab_ocr/.
"""
import json
import random
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageEnhance
import numpy as np

FONTS = "C:/Windows/Fonts/"
W, H = 1654, 2339  # A4 at 200 dpi


def font(name, size):
    return ImageFont.truetype(FONTS + name, size)


# Each layout: (name, font, header lines, rows, truth, style)
# A row is a list of cells drawn at the layout's column x positions.
LAYOUTS = []


def layout(name, fnt, cols, header, rows, truth, title="BİYOKİMYA SONUÇ RAPORU",
           size=30, leaders=False, two_col=None):
    LAYOUTS.append(dict(name=name, font=fnt, cols=cols, header=header, rows=rows,
                        truth=truth, title=title, size=size, leaders=leaders,
                        two_col=two_col))


PATIENT = ["Hasta Adı Soyadı: TEST HASTA", "Doğum Tarihi: 03.04.1985",
           "Numune Alma Tarihi: 15.12.2026 08:42", "Protokol No: 0000123"]

# 1. Classic table, upper case, H/L flags in their own column.
layout("t1_classic_table", "arial.ttf", [90, 760, 960, 1150, 1330], PATIENT, [
    ["Test Adı", "Sonuç", "", "Birim", "Referans Aralığı"],
    ["GLUKOZ", "126", "H", "mg/dL", "70 - 100"],
    ["HbA1c (HPLC)", "7,4", "H", "%", "4 - 6"],
    ["ÜRE", "28", "", "mg/dL", "17 - 43"],
    ["KREATİNİN", "0,92", "", "mg/dL", "0,5 - 1,1"],
    ["TOTAL KOLESTEROL", "221", "H", "mg/dL", "0 - 200"],
    ["LDL KOLESTEROL", "142", "H", "mg/dL", "0 - 130"],
    ["HDL KOLESTEROL", "44", "", "mg/dL", "> 40"],
    ["TRİGLİSERİT", "176", "H", "mg/dL", "0 - 150"],
    ["ALT (SGPT)", "24", "", "U/L", "0 - 35"],
    ["AST (SGOT)", "21", "", "U/L", "0 - 35"],
    ["SODYUM (Na)", "139", "", "mmol/L", "136 - 145"],
    ["POTASYUM (K)", "4,3", "", "mmol/L", "3,5 - 5,1"],
], {"FASTING_GLUCOSE": 126, "HBA1C": 7.4, "CREATININE": 0.92,
    "TOTAL_CHOLESTEROL": 221, "LDL": 142, "HDL": 44, "TRIGLYCERIDES": 176,
    "ALT": 24, "AST": 21, "SODIUM": 139, "POTASSIUM": 4.3})

# 2. Dotted leaders, mixed case, value and unit together.
layout("t2_dotted_leaders", "times.ttf", [90, 900, 1250], [
    "Sayın TEST HASTA", "Kabul Tarihi: 12/12/2026", "Doğum tarihi: 11/09/1979"], [
    ["Tetkik", "Sonuç", "Referans"],
    ["Açlık Kan Şekeri", "98 mg/dL", "70-100"],
    ["Hemoglobin A1c", "6,1 %", "4,0-6,0"],
    ["Kreatinin", "1,08 mg/dL", "0,7-1,2"],
    ["eGFR (CKD-EPI)", "78 mL/dk/1,73m²", ">60"],
    ["Vitamin B12", "245 pg/mL", "197-771"],
    ["TSH", "3,42 µIU/mL", "0,27-4,2"],
    ["Hemoglobin", "13,8 g/dL", "12-16"],
], {"FASTING_GLUCOSE": 98, "HBA1C": 6.1, "CREATININE": 1.08, "EGFR": 78,
    "VITAMIN_B12": 245, "TSH": 3.42, "HEMOGLOBIN": 13.8},
    title="Laboratuvar Tetkik Sonuçları", leaders=True)

# 3. Reference range BEFORE the result.
layout("t3_range_first", "calibri.ttf", [90, 700, 1000, 1250], PATIENT[:3], [
    ["Parametre", "Referans", "Sonuç", "Birim"],
    ["Glukoz (açlık)", "70 - 100", "143", "mg/dL"],
    ["HbA1c", "4,0 - 6,0", "8,2", "%"],
    ["LDL-Kolesterol", "0 - 130", "118", "mg/dL"],
    ["HDL-Kolesterol", "40 - 60", "39", "mg/dL"],
    ["Trigliserid", "0 - 150", "212", "mg/dL"],
    ["C-Peptid", "1,1 - 4,4", "0,6", "ng/mL"],
    ["Anti-GAD", "0 - 5", "38", "IU/mL"],
], {"FASTING_GLUCOSE": 143, "HBA1C": 8.2, "LDL": 118, "HDL": 39,
    "TRIGLYCERIDES": 212, "C_PEPTIDE": 0.6, "GAD_ANTIBODY": 38}, size=32)

# 4. English, SI units.
layout("t4_english_si", "arial.ttf", [90, 760, 1000, 1250], [
    "Patient: TEST PATIENT", "Date of birth: 22/06/1990",
    "Sample collected: 10/12/2026"], [
    ["Test", "Result", "Units", "Reference"],
    ["Fasting plasma glucose", "6.9", "mmol/L", "3.9 - 5.5"],
    ["HbA1c (IFCC)", "58", "mmol/mol", "20 - 42"],
    ["Total cholesterol", "5.6", "mmol/L", "< 5.2"],
    ["LDL cholesterol", "3.4", "mmol/L", "< 3.0"],
    ["HDL cholesterol", "1.1", "mmol/L", "> 1.0"],
    ["Triglycerides", "2.1", "mmol/L", "< 1.7"],
    ["Creatinine", "88", "umol/L", "59 - 104"],
    ["Potassium", "4.6", "mmol/L", "3.5 - 5.1"],
], {"FASTING_GLUCOSE": 124, "HBA1C": 7.5, "TOTAL_CHOLESTEROL": 217,
    "LDL": 131, "HDL": 43, "TRIGLYCERIDES": 186, "CREATININE": 1.0,
    "POTASSIUM": 4.6}, title="CLINICAL CHEMISTRY REPORT")

# 5. Two tables side by side on one page.
layout("t5_two_columns", "arial.ttf", [80, 420, 560], PATIENT[:3], [
    ["Test", "Sonuç", "Birim"],
    ["Glukoz", "104", "mg/dL"],
    ["HbA1c", "5,9", "%"],
    ["Kreatinin", "0,78", "mg/dL"],
    ["LDL", "97", "mg/dL"],
    ["HDL", "61", "mg/dL"],
], {"FASTING_GLUCOSE": 104, "HBA1C": 5.9, "CREATININE": 0.78, "LDL": 97,
    "HDL": 61, "ALT": 18, "AST": 23, "TSH": 1.87, "SODIUM": 141,
    "POTASSIUM": 4.1},
    two_col=[["Test", "Sonuç", "Birim"],
             ["ALT", "18", "U/L"],
             ["AST", "23", "U/L"],
             ["TSH", "1,87", "mIU/L"],
             ["Sodyum", "141", "mmol/L"],
             ["Potasyum", "4,1", "mmol/L"]])

# 6. Kidney / diabetes follow-up panel.
layout("t6_kidney_panel", "segoeui.ttf", [90, 820, 1050, 1300], PATIENT[:3], [
    ["Tetkik Adı", "Sonuç", "Birim", "Referans"],
    ["Mikroalbümin/Kreatinin Oranı", "42", "mg/g", "0 - 30"],
    ["Kreatinin", "1,21", "mg/dL", "0,7 - 1,2"],
    ["eGFR", "64", "mL/dk/1,73m²", "> 90"],
    ["İdrarda Glukoz", "Negatif", "", "Negatif"],
    ["İdrarda Keton", "Negatif", "", "Negatif"],
    ["Kan Ketonu (Beta-hidroksibütirat)", "0,4", "mmol/L", "0 - 0,6"],
    ["Sodyum", "137", "mmol/L", "136 - 145"],
    ["Potasyum", "5,2", "mmol/L", "3,5 - 5,1"],
], {"UACR": 42, "CREATININE": 1.21, "EGFR": 64, "BLOOD_KETONE": 0.4,
    "SODIUM": 137, "POTASSIUM": 5.2}, size=28)

# 7. Flags glued to the value: "*", arrows, "(H)".
layout("t7_flags", "arial.ttf", [90, 800, 1050, 1300], PATIENT[:3], [
    ["Test", "Sonuç", "Birim", "Referans"],
    ["Açlık Glukozu", "*131", "mg/dL", "70-100"],
    ["HbA1c", "7,9 ↑", "%", "4-6"],
    ["Tokluk Kan Şekeri", "212 (H)", "mg/dL", "< 140"],
    ["Total Kolesterol", "189", "mg/dL", "< 200"],
    ["LDL Kolesterol", "126 *", "mg/dL", "< 130"],
    ["Trigliserit", "155 ↑", "mg/dL", "< 150"],
], {"FASTING_GLUCOSE": 131, "HBA1C": 7.9, "POSTPRANDIAL_GLUCOSE_2H": 212,
    "TOTAL_CHOLESTEROL": 189, "LDL": 126, "TRIGLYCERIDES": 155})

# 8. Full blood count + chemistry: many tests that must NOT be picked up.
layout("t8_cbc_noise", "arial.ttf", [90, 760, 980, 1230], PATIENT[:3], [
    ["Test", "Sonuç", "Birim", "Referans"],
    ["WBC", "7,2", "10^3/µL", "4,5 - 11"],
    ["RBC", "4,81", "10^6/µL", "4,2 - 5,4"],
    ["HGB", "14,1", "g/dL", "12 - 16"],
    ["HCT", "42,3", "%", "37 - 47"],
    ["MCH", "29,3", "pg", "27 - 31"],
    ["MCHC", "33,3", "g/dL", "32 - 36"],
    ["PLT", "265", "10^3/µL", "150 - 400"],
    ["Total Bilirubin", "0,6", "mg/dL", "0,3 - 1,2"],
    ["Albümin", "4,4", "g/dL", "3,5 - 5,2"],
    ["Ürik Asit", "5,1", "mg/dL", "2,4 - 5,7"],
    ["Kalsiyum", "9,6", "mg/dL", "8,6 - 10,2"],
    ["Ferritin", "88", "ng/mL", "13 - 150"],
    ["Serbest T4", "1,2", "ng/dL", "0,9 - 1,7"],
    ["Glukoz", "91", "mg/dL", "70 - 100"],
    ["Kreatinin Klirensi", "102", "mL/dk", "> 90"],
], {"HEMOGLOBIN": 14.1, "FASTING_GLUCOSE": 91}, title="HEMOGRAM VE BİYOKİMYA")


def draw_table(d, x0, y, cols, rows, fnt, bold, leaders, size):
    line_h = int(size * 1.9)
    for i, row in enumerate(rows):
        f = bold if i == 0 else fnt
        for c, cell in enumerate(row):
            d.text((x0 + cols[c] - cols[0], y), cell, font=f, fill=(20, 20, 20))
        if leaders and i > 0:
            w = d.textlength(row[0], font=fnt)
            x = x0 + w + 12
            while x < x0 + cols[1] - cols[0] - 24:
                d.text((x, y), ".", font=fnt, fill=(90, 90, 90))
                x += 12
        if i == 0:
            d.line((x0 - 10, y + line_h - 14, x0 + 1480, y + line_h - 14),
                   fill=(60, 60, 60), width=2)
        y += line_h
    return y


def render(lay):
    img = Image.new("RGB", (W, H), "white")
    d = ImageDraw.Draw(img)
    size = lay["size"]
    fnt = font(lay["font"], size)
    bold_name = {"arial.ttf": "arialbd.ttf", "times.ttf": "timesbd.ttf",
                 "calibri.ttf": "calibrib.ttf", "segoeui.ttf": "segoeuib.ttf"}
    bold = font(bold_name[lay["font"]], size)
    d.text((90, 90), "ÖRNEK SAĞLIK LABORATUVARI", font=font(bold_name[lay["font"]], 44),
           fill=(30, 60, 120))
    d.text((90, 160), lay["title"], font=bold, fill=(20, 20, 20))
    y = 250
    for h in lay["header"]:
        d.text((90, y), h, font=fnt, fill=(20, 20, 20))
        y += int(size * 1.6)
    y += 40
    if lay["two_col"]:
        draw_table(d, 80, y, lay["cols"], lay["rows"], fnt, bold, False, size)
        draw_table(d, 880, y, lay["cols"], lay["two_col"], fnt, bold, False, size)
        y += len(lay["rows"]) * int(size * 1.9)
    else:
        y = draw_table(d, 90, y, lay["cols"], lay["rows"], fnt, bold,
                       lay["leaders"], size)
    d.text((90, y + 80), "Onaylayan: Uzm. Dr. ÖRNEK  -  Bu rapor örnek amaçlıdır.",
           font=font(lay["font"], 24), fill=(80, 80, 80))
    return img


def photo(img, seed):
    """A phone photo of the paper: tilt, perspective, shadow, blur, noise."""
    rnd = random.Random(seed)
    angle = rnd.choice([-1, 1]) * rnd.uniform(1.5, 3.5)
    canvas = Image.new("RGB", (W + 300, H + 300), (120, 110, 95))
    canvas.paste(img, (150, 150))
    canvas = canvas.rotate(angle, resample=Image.BICUBIC, fillcolor=(120, 110, 95))
    # mild perspective: top edge narrower
    dx = rnd.uniform(30, 70)
    cw, ch = canvas.size
    coeffs = _perspective_coeffs(
        [(0, 0), (cw, 0), (cw, ch), (0, ch)],
        [(dx, 0), (cw - dx, 0), (cw, ch), (0, ch)])
    canvas = canvas.transform(canvas.size, Image.PERSPECTIVE, coeffs, Image.BICUBIC)
    arr = np.asarray(canvas).astype(np.float32)
    # shadow: brightness falls off towards one corner
    yy, xx = np.mgrid[0:ch, 0:cw]
    shade = 1 - 0.35 * ((xx / cw) * 0.6 + (yy / ch) * 0.4)
    arr *= shade[..., None]
    arr += np.random.default_rng(seed).normal(0, 7, arr.shape)
    canvas = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    canvas = canvas.filter(ImageFilter.GaussianBlur(1.1))
    canvas = ImageEnhance.Contrast(canvas).enhance(0.85)
    return canvas.resize((int(cw * 0.75), int(ch * 0.75)), Image.LANCZOS)


def _perspective_coeffs(src, dst):
    m = []
    for (x, y), (u, v) in zip(dst, src):
        m.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
        m.append([0, 0, 0, x, y, 1, -v * x, -v * y])
    a = np.array(m, dtype=np.float64)
    b = np.array(src, dtype=np.float64).reshape(8)
    return np.linalg.solve(a, b).tolist()


def main(out):
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    truth = {}
    for i, lay in enumerate(LAYOUTS):
        img = render(lay)
        base = lay["name"]
        img.save(out / f"{base}__scan.png")
        photo(img, 100 + i).save(out / f"{base}__photo.jpg", quality=70)
        img.resize((W // 2, H // 2), Image.LANCZOS).save(
            out / f"{base}__lowres.jpg", quality=60)
        for v in ("scan.png", "photo.jpg", "lowres.jpg"):
            truth[f"{base}__{v}"] = lay["truth"]
        if base in ("t1_classic_table", "t4_english_si"):
            img.save(out / f"{base}__scanned.pdf", resolution=200)
            truth[f"{base}__scanned.pdf"] = lay["truth"]
    # Not scored: a blank page, for the "nothing to read" case.
    Image.new("RGB", (W, H), "white").save(out / "extra_blank.png")
    (out / "truth.json").write_text(json.dumps(truth, indent=1, ensure_ascii=False),
                                    encoding="utf-8")
    print(f"{len(truth)} files -> {out}")


if __name__ == "__main__":
    main(sys.argv[1])
