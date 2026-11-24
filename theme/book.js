/* Progressive enhancement: all pages and navigation work without JavaScript. */
(() => {
  "use strict";
  const html = document.documentElement;
  const body = document.body;
  const storage = {
    get(key) { try { return localStorage.getItem(key); } catch { return null; } },
    set(key, value) { try { localStorage.setItem(key, value); } catch {} }
  };
  const themes = ["auto", "light", "dark"];
  const saved = storage.get("zig-bbq-viewer-theme");
  const theme = themes.includes(saved) ? saved : html.dataset.defaultTheme;
  function setTheme(value) {
    html.dataset.zigMarkdownTheme = value;
    const select = document.querySelector("#theme-select");
    if (select) {
      select.value = value;
      select.title = select.selectedOptions[0].title;
    }
  }
  setTheme(theme);
  document.querySelector("#theme-select")?.addEventListener("change", event => {
    setTheme(event.target.value);
    storage.set("zig-bbq-viewer-theme", event.target.value);
  });
  const mobile = matchMedia("(max-width: 680px)");
  const shell = document.querySelector("#zig-md-shell");
  const decrease = document.querySelector("#font-decrease");
  const increase = document.querySelector("#font-increase");
  if (decrease && increase) {
    const key = "zig-bbq-font-size";
    const min = 12, max = 32, step = 2, defaultSize = 16;
    const savedSize = Number(storage.get(key));
    let size = savedSize >= min && savedSize <= max && savedSize % step === 0 ? savedSize : defaultSize;
    function applySize() {
      shell.style.setProperty("--zig-md-font-size", (size / defaultSize) + "rem");
      decrease.disabled = size === min;
      increase.disabled = size === max;
    }
    function changeSize(delta) {
      size = Math.max(min, Math.min(max, size + delta));
      applySize();
      storage.set(key, String(size));
    }
    applySize();
    decrease.hidden = increase.hidden = false;
    decrease.addEventListener("click", () => changeSize(-step));
    increase.addEventListener("click", () => changeSize(step));
  }
  const toolbar = document.querySelector(".menu-bar, .print-controls");
  if (toolbar) {
    const syncToolbarHeight = () => html.style.setProperty("--book-toolbar-height", toolbar.getBoundingClientRect().height + "px");
    syncToolbarHeight();
    new ResizeObserver(syncToolbarHeight).observe(toolbar);
  }
  const toggle = document.querySelector("#sidebar-toggle");
  function sidebar(open) {
    body.classList.toggle("sidebar-open", mobile.matches && open);
    if (!body.classList.contains("print-view")) shell?.classList.toggle("has-toc", open);
    toggle?.setAttribute("aria-expanded", String(open));
  }
  sidebar(!mobile.matches);
  toggle?.addEventListener("click", () => sidebar(toggle.getAttribute("aria-expanded") !== "true"));
  document.querySelector("#sidebar-backdrop")?.addEventListener("click", () => sidebar(false));
  mobile.addEventListener("change", () => sidebar(!mobile.matches));
  // Open the current chapter; collapse other parts while keeping their labels visible.
  document.querySelectorAll(".chapter details").forEach(details => {
    details.open = !!details.querySelector('[aria-current="page"]');
  });
  const active = document.querySelector('.chapter [aria-current="page"]');
  if (active && !mobile.matches) active.scrollIntoView({ block: "center" });
  document.querySelector("#print-button")?.addEventListener("click", () => window.print());
  document.querySelectorAll("pre:has(> code)").forEach(pre => {
    const code = pre.querySelector("code");
    const text = code.textContent;
    const marker = pre.previousElementSibling;
    const sourceId = marker?.dataset.copyFrom;
    if (sourceId) marker.remove();
    const block = document.createElement("div");
    block.className = "code-block zig-md-code-block";
    pre.before(block);
    block.append(pre);
    const language = pre.dataset.language ||
      [...code.classList].find(name => name.startsWith("language-"))?.slice(9);
    if (language) {
      pre.dataset.language = language;
      block.classList.add("has-language");
      const label = document.createElement("span");
      label.className = "zig-md-language";
      label.textContent = language;
      block.append(label);
    }
    if (body.dataset.lineNumbers === "true" && !body.classList.contains("print-view")) {
      const lines = document.createElement("span");
      lines.className = "line-numbers";
      lines.setAttribute("aria-hidden", "true");
      const count = text.replace(/\n$/, "").split("\n").length;
      lines.textContent = Array.from({ length: count }, (_, i) => i + 1).join("\n");
      block.prepend(lines);
      block.classList.add("has-lines");
    }
    if (body.dataset.copy === "true") {
      const button = document.createElement("button");
      button.className = "copy-code zig-md-copy";
      button.type = "button";
      const label = sourceId ? "Copy full source" : "Copy";
      button.textContent = label;
      button.setAttribute("aria-label", sourceId ? "Copy full source file to clipboard" : "Copy displayed code to clipboard");
      button.addEventListener("click", async () => {
        try {
          const value = sourceId ? document.getElementById(sourceId).content.textContent : text;
          if (navigator.clipboard && window.isSecureContext) {
            await navigator.clipboard.writeText(value);
          } else {
            const input = document.createElement("textarea");
            input.value = value;
            input.style.position = "fixed";
            input.style.opacity = "0";
            body.append(input);
            input.select();
            const copied = document.execCommand("copy");
            input.remove();
            button.focus();
            if (!copied) throw new Error("Clipboard unavailable");
          }
          button.textContent = "Copied";
        } catch { button.textContent = "Copy failed"; }
        setTimeout(() => { button.textContent = label; }, 1500);
      });
      block.append(button);
    }
  });
  let indexPromise;
  function loadIndex() {
    if (!indexPromise) indexPromise = new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = body.dataset.root + "search-index.js";
      script.onload = () => resolve(window.BOOK_SEARCH);
      script.onerror = () => { indexPromise = null; script.remove(); reject(new Error("Search index could not be loaded.")); };
      document.head.append(script);
    });
    return indexPromise;
  }
  const input = document.querySelector("#search-input");
  const searchForm = document.querySelector("#search-form");
  const searchToggle = document.querySelector("#search-toggle");
  const results = document.querySelector("#search-results");
  const content = document.querySelector("#content");
  let searchSequence = 0;
  async function search() {
    const sequence = ++searchSequence;
    const query = input.value.trim();
    results.hidden = !query;
    content.hidden = !!query;
    document.querySelector(".page-navigation").hidden = !!query;
    if (!query) return;
    const status = document.querySelector("#search-status");
    const list = results.querySelector("ol");
    status.textContent = "Searching…";
    list.replaceChildren();
    try {
      const index = await loadIndex();
      if (sequence !== searchSequence) return;
      const terms = query.toLocaleLowerCase().split(/\s+/).filter(Boolean);
      const matches = [];
      for (const page of index.pages) {
        const title = page.title.toLocaleLowerCase();
        const text = page.text.toLocaleLowerCase();
        if (terms.every(term => title.includes(term) || text.includes(term))) {
          matches.push({ page, score: terms.reduce((score, term) => score + (title.includes(term) ? 2 : 1), 0) });
        }
      }
      matches.sort((a, b) => b.score - a.score);
      status.textContent = matches.length + " matching pages" + (matches.length > index.limit ? " (showing " + index.limit + ")" : "");
      for (const { page } of matches.slice(0, index.limit)) {
        const li = document.createElement("li");
        const a = document.createElement("a");
        a.href = body.dataset.root + page.url;
        a.textContent = page.title;
        const p = document.createElement("p");
        const location = Math.max(0, page.text.toLocaleLowerCase().indexOf(terms[0]) - 70);
        const words = page.text.slice(location).split(/\s+/).slice(0, index.teaserWords);
        p.textContent = (location ? "…" : "") + words.join(" ") + "…";
        li.append(a, p);
        list.append(li);
      }
    } catch (error) {
      if (sequence === searchSequence) status.textContent = error.message;
    }
  }
  let debounce;
  function setSearchOpen(open) {
    searchForm.hidden = !open;
    searchToggle.setAttribute("aria-expanded", String(open));
    const label = open ? "Hide search" : "Show search";
    searchToggle.setAttribute("aria-label", label);
    searchToggle.title = label;
    if (open) {
      if (mobile.matches) sidebar(false);
      input.focus();
    } else {
      clearTimeout(debounce);
      input.value = "";
      search();
      searchToggle.focus();
    }
  }
  searchToggle?.addEventListener("click", () => setSearchOpen(searchForm.hidden));
  input?.addEventListener("input", () => { clearTimeout(debounce); debounce = setTimeout(search, 150); });
  searchForm?.addEventListener("submit", event => {
    event.preventDefault();
    clearTimeout(debounce);
    search();
  });
  document.addEventListener("keydown", event => {
    if (event.key === "Escape") {
      if (searchForm && !searchForm.hidden) setSearchOpen(false);
      if (mobile.matches) sidebar(false);
    }
    if (event.key === "/" && input && !/INPUT|TEXTAREA|SELECT/.test(event.target.tagName) && !event.target.isContentEditable) {
      event.preventDefault();
      setSearchOpen(true);
    }
  });
})();
