import { API_URL } from "../config.js";
import { downloadPdf } from "./pdf.js";
const $ = id => document.getElementById(id);
const colors = ["#167d72","#4169a1","#a65a28","#7754a3","#a03d67","#637b29","#237d9b","#b34c40","#5c62a6","#827038","#298264","#a14888","#476a7b","#98602e","#5262b1"];
const statuses = ["Dentro da validade","Vence em breve","Vencido","Retirado"];
const storedStatuses = ["Em estoque","Retirado"];
let token = sessionStorage.getItem("refluxos-session") || localStorage.getItem("refluxos-session") || "", state = null, tab = "records", busy = false;
const el = (tag, text, cls) => { const n = document.createElement(tag); if (text != null) n.textContent = text; if (cls) n.className = cls; return n; };
function button(text, fn, cls = "secondary") { const b = el("button", text, cls); b.type = "button"; b.onclick = () => run(fn); return b; }
function notice(message, ok = false) { $("notice").textContent = message; $("notice").className = ok ? "ok" : ""; }
async function run(fn) { try { await fn(); } catch (e) { notice(e.message || "Falha na operação."); } }
async function api(action, data = {}) {
  if (!/^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(API_URL)) throw new Error("Configure a URL do Supabase em config.js antes de entrar.");
  const response = await fetch(API_URL + "/functions/v1/gateway", {
    method: "POST", headers: { "Content-Type": "application/json", "x-session-token": token },
    body: JSON.stringify({ action, data }), cache: "no-store", credentials: "omit"
  });
  const body = await response.json();
  if (!body.ok) {
    if (body.auth === false) signedOut();
    throw new Error(body.error || "Serviço indisponível.");
  }
  return body.data;
}
function signedOut() {
  token = ""; state = null; sessionStorage.removeItem("refluxos-session"); localStorage.removeItem("refluxos-session");
  $("app").hidden = true; $("login").hidden = false; $("admin-tab").hidden = true;
  $("rows").replaceChildren(); $("request-list").replaceChildren(); $("users").replaceChildren();
  $("sector-fields").replaceChildren(); $("stats").replaceChildren(); $("identity").textContent = "";
  if ($("dialog").open) $("dialog").close();
}
async function refresh() {
  if (!token || busy) return;
  busy = true;
  try {
    const next = await api("snapshot");
    if (JSON.stringify(next) !== JSON.stringify(state)) { state = next; render(); }
    $("login").hidden = true; $("app").hidden = false;
  } finally { busy = false; }
}
function sectorName(id) { return state?.sectors.find(s => s.id === id)?.name || "Setor " + id; }
function dateBR(d) { return d.split("-").reverse().join("/"); }
function localDate() { const d = new Date(); return [d.getFullYear(),String(d.getMonth()+1).padStart(2,"0"),String(d.getDate()).padStart(2,"0")].join("-"); }
function expiryStatus(r) {
  if (r.status === "Retirado") return "Retirado";
  const days = Math.floor((Date.parse(r.date) - Date.parse(localDate())) / 86400000);
  if (days < 0) return "Vencido";
  if (days <= 7) return "Vence em breve";
  return "Dentro da validade";
}
function active() { return state.records.filter(r => r.status !== "Retirado"); }
function setTab(name) {
  if (name === "admin" && state?.role !== "admin") return;
  tab = name;
  for (const id of ["records","requests","admin"]) $(id).hidden = id !== name;
  document.querySelectorAll("[data-tab]").forEach(b => b.classList.toggle("active", b.dataset.tab === name));
}
function render() {
  $("identity").textContent = state.username + (state.role === "admin" ? " · Administrador" : " · Colaborador");
  $("admin-tab").hidden = state.role !== "admin";
  $("add").textContent = state.role === "admin" ? "Adicionar produto" : "Solicitar produto";
  if (tab === "admin" && state.role !== "admin") tab = "records";
  setTab(tab);
  const stats = $("stats"); stats.replaceChildren();
  for (const [label,count] of [["Não retirados",active().length], ...statuses.map(s => [s,state.records.filter(r => expiryStatus(r) === s).length]),["Solicitações pendentes",state.requests.filter(r => r.state === "pending").length]]) {
    const box = el("div"); box.append(el("strong", count),el("span",label)); stats.append(box);
  }
  const filter = $("sector-filter"), old = filter.value;
  filter.replaceChildren(new Option("Todos",""));
  state.sectors.forEach(s => filter.add(new Option(sectorName(s.id),String(s.id))));
  filter.value = old;
  renderRows(); renderRequests(); if (state.role === "admin") renderAdmin();
}
function renderRows() {
  if (!state) return;
  const search = $("search").value.toLocaleLowerCase("pt-BR"), sector = $("sector-filter").value, status = $("status-filter").value;
  const rows = $("rows"); rows.replaceChildren();
  for (const r of state.records) {
    const currentStatus = expiryStatus(r);
    if (sector && sector !== String(r.sector) || status && status !== currentStatus ||
      ![r.product_name,r.lm,sectorName(r.sector),r.author].join(" ").toLocaleLowerCase("pt-BR").includes(search)) continue;
    const tr = el("tr");
    for (const value of [r.product_name || r.lm,r.lm,sectorName(r.sector),r.quantity,dateBR(r.date)]) tr.append(el("td",value));
    const statusCell = el("td"), statusBadge = el("span",currentStatus,"badge");
    if (currentStatus === "Vencido") statusBadge.style.background = "#f9dadd";
    else if (currentStatus === "Vence em breve") statusBadge.style.background = "#fff0c2";
    else if (currentStatus === "Retirado") statusBadge.style.background = "#e5edf1";
    statusCell.append(statusBadge); tr.append(statusCell,el("td",r.author));
    const actions = el("td"); actions.append(button(state.role === "admin" ? "Editar" : "Solicitar edição",() => recordDialog(r)),
      button(state.role === "admin" ? "Excluir" : "Solicitar exclusão",() => deleteRecord(r),"danger"));
    tr.append(actions); rows.append(tr);
  }
  if (!rows.children.length) { const tr = el("tr"), td = el("td","Nenhum produto encontrado."); td.colSpan=8; tr.append(td); rows.append(tr); }
}
function field(label, name, type, value, attrs = {}) {
  const wrap = el("label",label), input = el(type === "select" ? "select" : "input");
  if (type !== "select") input.type = type;
  input.name = name;
  for (const [key,val] of Object.entries(attrs)) input.setAttribute(key,val);
  if (type === "select") for (const [v,t] of value) input.add(new Option(t,v));
  else input.value = value ?? "";
  wrap.append(input); return wrap;
}
function dialog(title, fields, confirm, submit) {
  const d = $("dialog"); $("dialog-title").textContent = title;
  $("dialog-fields").replaceChildren(...fields); $("confirm").textContent = confirm;
  $("dialog-form").onsubmit = async e => {
    e.preventDefault(); const values = Object.fromEntries(new FormData(e.currentTarget));
    $("confirm").disabled = true;
    try { await submit(values); d.close(); } catch (err) { notice(err.message); d.close(); }
    finally { $("confirm").disabled = false; $("dialog-fields").replaceChildren(); }
  };
  d.showModal();
}
async function mutate(action,data,message) { await api(action,data); notice(message,true); await refresh(); }
function recordDialog(r) {
  const sectors = state.sectors.map(s => [String(s.id),sectorName(s.id)]);
  const fields = [
    field("Nome do produto","product_name","text",r?.product_name || "",{required:"",maxlength:"120"}),
    field("Código/EAN","lm","text",r?.lm || "",{required:"",maxlength:"40",pattern:"[A-Za-z0-9./_\\-]+"}),
    field("Setor","sector","select",sectors),
    field("Quantidade","quantity","number",r?.quantity || 1,{required:"",min:"1",max:"1000000",step:"1"}),
    field("Validade","date","date",r?.date || localDate(),{required:"",min:"2000-01-01",max:"2100-12-31"}),
    field("Situação no estoque","status","select",storedStatuses.map(s => [s,s]))
  ];
  fields[2].querySelector("select").value = String(r?.sector || 1);
  fields[5].querySelector("select").value = r?.status === "Retirado" ? "Retirado" : "Em estoque";
  dialog(r ? "Editar produto" : "Novo produto",fields,state.role === "admin" ? "Salvar" : "Solicitar",async v => {
    const payload = {...v, sector:Number(v.sector),quantity:Number(v.quantity), ...(r ? {id:r.id,version:r.version} : {})};
    await mutate("record",{kind:r ? "update" : "create",payload},state.role === "admin" ? "Produto salvo." : "Solicitação enviada ao administrador.");
  });
}
function deleteRecord(r) {
  dialog(state.role === "admin" ? "Excluir produto?" : "Solicitar exclusão?",[el("p",(r.product_name || r.lm) + " · Código " + r.lm + " · " + sectorName(r.sector))],"Confirmar",
    async () => mutate("record",{kind:"delete",payload:{id:r.id,version:r.version}},state.role === "admin" ? "Produto excluído." : "Solicitação enviada."));
}
function renderRequests() {
  $("request-help").textContent = state.role === "admin" ? "Analise as solicitações dos colaboradores." : "Acompanhe suas solicitações.";
  const list = $("request-list"); list.replaceChildren();
  const kinds = {create:"Criação",update:"Edição",delete:"Exclusão"}, labels = {pending:"Pendente",approved:"Aprovada",rejected:"Recusada"};
  for (const r of state.requests) {
    const box = el("div",null,"item"); box.append(el("strong",kinds[r.kind] + " · " + labels[r.state]),el("p","Por " + r.author_name + " · " + new Date(r.created_at).toLocaleString("pt-BR")));
    if (r.state === "pending") {
      const p = r.payload;
      const original = state.records.find(x => x.id === p.id);
      box.append(el("p",r.kind === "delete" ? "Excluir " + (original?.product_name || original?.lm || "produto indisponível") : [p.product_name,p.lm,sectorName(p.sector),"Qtd. " + p.quantity,"Validade " + dateBR(p.date),expiryStatus(p)].join(" · ")));
      if (state.role === "admin") {
        const actions = el("div",null,"actions");
        for (const [label,decision] of [["Aprovar","approve"],["Recusar","reject"]])
          actions.append(button(label,() => mutate("review",{id:r.id,decision},"Solicitação analisada."),decision === "approve" ? "" : "secondary"));
        box.append(actions);
      }
    }
    list.append(box);
  }
  if (!list.children.length) list.append(el("p","Nenhuma solicitação."));
}
function renderAdmin() {
  const users = $("users"); users.replaceChildren();
  for (const u of state.users) {
    const box = el("div",null,"item"); box.append(el("strong",u.username + " · " + (u.role === "admin" ? "Administrador" : "Colaborador")));
    if (u.role !== "admin") {
      const a = el("div",null,"actions");
      a.append(button("Redefinir senha",() => dialog("Redefinir senha de " + u.username,[field("Nova senha","password","password","",{required:"",minlength:"12",maxlength:"72",autocomplete:"new-password"})],"Redefinir",v => mutate("reset_password",{id:u.id,...v},"Senha redefinida."))),
      button("Excluir conta",() => dialog("Excluir conta?",[el("p","A conta e suas solicitações serão removidas. A autoria dos produtos será anonimizada.")],"Excluir",() => mutate("delete_user",{id:u.id},"Conta excluída.")),"danger"));
      box.append(a);
    }
    users.append(box);
  }
  // Preserve unsaved sector edits during background refresh.
  if (!$("sector-fields").children.length) state.sectors.forEach(s =>
    $("sector-fields").append(field("Setor " + s.id,"s" + s.id,"text",s.name,{maxlength:"60"})));
}
$("login-form").onsubmit = async e => {
  e.preventDefault(); $("login-error").textContent = "";
  const form = e.currentTarget, values = Object.fromEntries(new FormData(form));
  const remember = $("remember-login").checked;
  const submit = form.querySelector("button"); submit.disabled = true;
  try {
    const login = await api("login",{...values,remember}); token = login.token;
    sessionStorage.removeItem("refluxos-session"); localStorage.removeItem("refluxos-session");
    (remember ? localStorage : sessionStorage).setItem("refluxos-session",token);
    form.reset(); await refresh();
  } catch (err) { $("login-error").textContent = err.message; }
  finally { submit.disabled = false; }
};
$("logout").onclick = () => run(async () => { try { await api("logout"); } finally { signedOut(); notice("Sessão encerrada.",true); } });
document.querySelectorAll("[data-tab]").forEach(b => b.onclick = () => setTab(b.dataset.tab));
$("add").onclick = () => recordDialog();
for (const id of ["search","sector-filter","status-filter"]) $(id).addEventListener("input",renderRows);
$("add-user").onclick = () => dialog("Adicionar usuário",[
  field("Nome de usuário","username","text","",{required:"",minlength:"3",maxlength:"32",pattern:"[A-Za-z0-9_.-]{3,32}",autocomplete:"off"}),
  field("Senha inicial · mínimo 12 caracteres","password","password","",{required:"",minlength:"12",maxlength:"72",autocomplete:"new-password"})
],"Criar conta",v => mutate("create_user",v,"Conta criada."));
$("sector-form").onsubmit = e => { e.preventDefault(); const v = new FormData(e.currentTarget);
  run(() => mutate("sectors",{names:state.sectors.map(s => v.get("s"+s.id))},"Setores salvos.")); };
$("purge").onclick = () => run(() => mutate("purge",{},"Registros técnicos antigos removidos."));
$("cancel").onclick = () => $("dialog").close();
$("copy").onclick = () => run(async () => {
  const text = active().map(r => [r.product_name || r.lm,"Código "+r.lm,sectorName(r.sector),"Qtd. "+r.quantity,"Validade "+dateBR(r.date),expiryStatus(r),"Por "+r.author].join(" | ")).join("\n") || "Nenhum produto em estoque.";
  await navigator.clipboard.writeText(text); notice("Produtos em estoque copiados.",true);
});
$("pdf").onclick = () => downloadPdf(active().map(r => ({...r,status:expiryStatus(r)})),sectorName);
function clock() { $("clock").textContent = new Date().toLocaleString("pt-BR",{dateStyle:"full",timeStyle:"medium"}); }
clock(); setInterval(clock,1000);
setInterval(() => { if (!document.hidden && token) run(refresh); },10000);
setInterval(() => { if (!document.hidden && state) render(); },60000);
document.addEventListener("visibilitychange",() => { if (!document.hidden && token) run(refresh); });
if (token) run(refresh);

