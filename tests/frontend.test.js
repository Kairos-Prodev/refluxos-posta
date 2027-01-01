import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
test("interface evita inserção de HTML com dados de usuários", async () => {
  const js = await readFile(new URL("../assets/app.js",import.meta.url),"utf8");
  assert.doesNotMatch(js,/\.innerHTML\s*=|insertAdjacentHTML|\beval\s*\(/);
  assert.match(js,/textContent/);
});
test("PDF gera estrutura válida e escapa caracteres especiais", async () => {
  const { downloadPdf } = await import("../assets/pdf.js");
  const originalURL = URL.createObjectURL, originalRevoke = URL.revokeObjectURL;
  let blob, clicked = false;
  URL.createObjectURL = b => { blob=b; return "blob:test"; };
  URL.revokeObjectURL = () => {};
  globalThis.document = {createElement:() => ({click:() => {clicked=true;}})};
  try {
    downloadPdf([{sector:1,product_name:"Maçã",lm:"7891234567890",quantity:2,date:"2026-01-02",status:"Vence em breve",author:"João"}],() => "Setor 1");
    const pdf = await blob.text();
    assert.ok(clicked); assert.ok(pdf.startsWith("%PDF-1.4"));
    assert.match(pdf,/xref/); assert.ok(pdf.includes("\\0501\\051"));
    assert.ok(pdf.includes("\\343"));
  } finally { URL.createObjectURL=originalURL; URL.revokeObjectURL=originalRevoke; delete globalThis.document; }
});
test("configuração pública não contém chave privilegiada", async () => {
  const config = await readFile(new URL("../config.js",import.meta.url),"utf8");
  assert.doesNotMatch(config,/eyJ[A-Za-z0-9_-]{20}|sb_secret_/);
});
test("a tela inclui atribuição discreta de auxílio de IA", async () => {
  const html = await readFile(new URL("../index.html",import.meta.url),"utf8");
  assert.match(html,/Desenvolvido com auxílio de IA/);
});

