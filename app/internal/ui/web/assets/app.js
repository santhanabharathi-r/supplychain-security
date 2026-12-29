// No framework, no inline script, no innerHTML: all text goes through
// textContent, so item names can never be interpreted as markup (XSS-safe by
// construction) and the strict Content-Security-Policy can stay in place.
"use strict";

const $ = (id) => document.getElementById(id);
const rows = $("rows");

function showError(msg) {
  const el = $("error");
  el.textContent = msg || "";
  el.hidden = !msg;
}

async function api(method, path, body) {
  const res = await fetch(path, {
    method,
    headers: body ? { "Content-Type": "application/json" } : undefined,
    body: body ? JSON.stringify(body) : undefined,
  });
  if (res.status === 204) return null;
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || `request failed (${res.status})`);
  return data;
}

function el(tag, text, cls) {
  const e = document.createElement(tag);
  if (text !== undefined) e.textContent = text;
  if (cls) e.className = cls;
  return e;
}

function button(label, cls, onClick) {
  const b = el("button", label, cls);
  b.type = "button";
  b.addEventListener("click", onClick);
  return b;
}

async function act(fn) {
  showError("");
  try { await fn(); await load(); } catch (e) { showError(e.message); }
}

function render(items) {
  rows.replaceChildren();
  $("count").textContent = items.length ? `(${items.length})` : "";
  $("empty").hidden = items.length > 0;
  for (const it of items) {
    const tr = el("tr");
    tr.append(el("td", it.name), el("td", String(it.quantity), "num"),
      el("td", new Date(it.updatedAt).toLocaleString()));
    const actions = el("td", undefined, "actions");
    const put = (q) => act(() => api("PUT", `/v1/items/${encodeURIComponent(it.id)}`,
      { name: it.name, quantity: q }));
    actions.append(
      button("−", "small", () => put(Math.max(0, it.quantity - 1))), " ",
      button("+", "small", () => put(it.quantity + 1)), " ",
      button("Delete", "small danger", () =>
        act(() => api("DELETE", `/v1/items/${encodeURIComponent(it.id)}`))));
    tr.append(actions);
    rows.append(tr);
  }
}

async function load() {
  render((await api("GET", "/v1/items")).items);
}

async function loadBuild() {
  try {
    const b = await api("GET", "/v1/build");
    const box = $("build");
    box.replaceChildren(el("b", "● running"), ` ${b.version} · ${String(b.commit).slice(0, 7)}`);
    box.title = `built: ${b.date}`;
  } catch {
    $("build").textContent = "build info unavailable";
  }
}

$("add-form").addEventListener("submit", (ev) => {
  ev.preventDefault();
  act(async () => {
    await api("POST", "/v1/items", {
      name: $("name").value.trim(),
      quantity: Number.parseInt($("quantity").value, 10),
    });
    $("add-form").reset();
    $("quantity").value = "1";
    $("name").focus();
  });
});

loadBuild();
load().catch((e) => showError(e.message));
