"use strict";
// Minimal chat client for POST /query. Everything rendered from the server is set via textContent, never parsed as HTML.
(function () {
  const $ = (id) => document.getElementById(id);
  const chat = $("chat");

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }

  async function checkHealth() {
    try {
      const r = await fetch("/health");
      const b = await r.json();
      $("status").textContent = "Service " + b.status + " · v" + b.version + " · " + b.chunks + " chunks · provider: " + b.provider;
    } catch (e) {
      $("status").textContent = "Service unreachable";
    }
  }

  function addMessage(role, text) {
    const m = el("div", "msg " + role);
    m.appendChild(el("p", "text", text));
    chat.appendChild(m);
    m.scrollIntoView({ block: "end" });
    return m;
  }

  async function ask(question, apiKey) {
    const r = await fetch("/query", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-API-Key": apiKey },
      body: JSON.stringify({ question: question }),
    });
    let body = null;
    try { body = await r.json(); } catch (_) { body = null; }
    if (!r.ok) {
      let detail = r.statusText;
      if (body && body.detail) detail = typeof body.detail === "string" ? body.detail : JSON.stringify(body.detail);
      throw new Error(r.status + ": " + detail);
    }
    return body;
  }

  function renderAnswer(m, body) {
    m.querySelector(".text").textContent = body.answer;
    if (body.abstained) m.classList.add("abstained");
    if (body.citations && body.citations.length) {
      const list = el("ul", "citations");
      body.citations.forEach(function (c) {
        list.appendChild(el("li", null, "[" + c.chunk_id + "] " + c.title + " — " + c.section));
      });
      m.appendChild(list);
    }
    const total = body.latency_ms && body.latency_ms.total_ms !== undefined ? body.latency_ms.total_ms + " ms" : "n/a";
    m.appendChild(el("p", "meta", "request " + body.request_id + " · provider " + body.provider + " · server time " + total));
  }

  $("ask-form").addEventListener("submit", async function (ev) {
    ev.preventDefault();
    const key = $("api-key").value.trim();
    const question = $("question").value.trim();
    if (!key) { $("api-key").focus(); return; }
    if (!question) return;
    addMessage("user", question);
    $("question").value = "";
    $("ask").disabled = true;
    const m = addMessage("assistant", "Thinking…");
    try {
      renderAnswer(m, await ask(question, key));
    } catch (e) {
      m.classList.add("error");
      m.querySelector(".text").textContent = "Error " + e.message;
    } finally {
      $("ask").disabled = false;
    }
  });

  checkHealth();
})();
