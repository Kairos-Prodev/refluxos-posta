// Minimal local PDF writer using the standard Helvetica / WinAnsi font.
const cp1252 = new Map([["€",128],["‘",145],["’",146],["“",147],["”",148],["–",150],["—",151]]);
function pdfText(value) {
  return Array.from(String(value)).map(c => {
    const n = cp1252.get(c) ?? c.codePointAt(0);
    if (n < 32 || n > 255) return "?";
    if (n > 126 || c === "(" || c === ")" || c === "\\")
      return "\\" + n.toString(8).padStart(3, "0");
    return c;
  }).join("");
}
export function downloadPdf(records, sectorName) {
  const lines = [];
  const date = new Date().toLocaleString("pt-BR");
  lines.push("CONTROLE DE VALIDADE - PRODUTOS EM ESTOQUE", "Gerado em " + date, "Total de produtos: " + records.length, "");
  for (const r of records) {
    const title = `Produto: ${r.product_name || r.lm} | Código/EAN: ${r.lm} | Setor: ${sectorName(r.sector)}`;
    // Wrap long product / sector names to fit the page.
    for (let i = 0; i < title.length; i += 82) lines.push(title.slice(i, i + 82));
    lines.push(`Quantidade: ${r.quantity} | Validade: ${r.date.split("-").reverse().join("/")}`);
    lines.push(`Situação: ${r.status}`);
    const author = "Adicionado por: " + r.author;
    for (let i = 0; i < author.length; i += 82) lines.push(author.slice(i, i + 82));
    lines.push("--------------------------------------------------------------------------------", "");
  }
  const pages = [];
  for (let i = 0; i < lines.length; i += 47) pages.push(lines.slice(i, i + 47));
  const objects = ["<< /Type /Catalog /Pages 2 0 R >>", "", "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"];
  const kids = [];
  for (let i = 0; i < pages.length; i++) {
    const pageId = objects.length + 1, streamId = pageId + 1;
    kids.push(pageId + " 0 R");
    const stream = "BT /F1 10 Tf 13 TL 40 800 Td\n" +
      pages[i].map((line, n) => (n ? "T* " : "") + "(" + pdfText(line) + ") Tj").join("\n") +
      "\nET\nBT /F1 9 Tf 40 25 Td (Página " + (i + 1) + " / " + pages.length + ") Tj ET";
    objects.push(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R >> >> /Contents ${streamId} 0 R >>`);
    // All characters are ASCII except the fixed footer; encode that text too.
    const safe = stream.replace(/Página/g, "P\\341gina");
    objects.push(`<< /Length ${safe.length} >>\nstream\n${safe}\nendstream`);
  }
  objects[1] = `<< /Type /Pages /Kids [${kids.join(" ")}] /Count ${pages.length} >>`;
  let pdf = "%PDF-1.4\n";
  const offsets = [0];
  objects.forEach((obj, i) => { offsets.push(pdf.length); pdf += `${i + 1} 0 obj\n${obj}\nendobj\n`; });
  const start = pdf.length;
  pdf += `xref\n0 ${offsets.length}\n0000000000 65535 f \n`;
  for (const offset of offsets.slice(1)) pdf += String(offset).padStart(10, "0") + " 00000 n \n";
  pdf += `trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n${start}\n%%EOF`;
  const url = URL.createObjectURL(new Blob([pdf], { type: "application/pdf" }));
  const link = document.createElement("a");
  link.href = url; link.download = "produtos-validade-" + new Date().toISOString().slice(0, 10) + ".pdf";
  link.click(); setTimeout(() => URL.revokeObjectURL(url), 1000);
}

