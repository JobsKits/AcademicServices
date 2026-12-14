// Keep input and scaling local to a diagram in both websites and offline readers.
window.JobsDiagramViewport = {
  mount(viewport, { initialZoom = 1 } = {}) {
    const svg = viewport.querySelector("svg");
    if (!svg) return () => {};
    const { width: drawingWidth, height: drawingHeight } = svg.viewBox.baseVal;
    if (!(drawingWidth > 0 && drawingHeight > 0)) return () => {};

    const originalAttributes = [viewport, svg].map((element) =>
      ["style", "tabindex", "aria-keyshortcuts"].map((name) => [name, element.getAttribute(name)]));
    const stage = document.createElement("div");
    svg.replaceWith(stage);
    stage.append(svg);
    Object.assign(viewport.style, {
      blockSize: "var(--diagram-viewport-height, clamp(260px, 64vh, 700px))",
      display: "block",
      overflow: "auto",
      scrollbarGutter: "stable",
      overscrollBehavior: "contain",
      touchAction: "none",
      userSelect: "none",
      cursor: "grab",
    });
    viewport.tabIndex = 0;
    viewport.setAttribute("aria-keyshortcuts", "+ - 0");
    Object.assign(stage.style, { display: "grid", placeItems: "center", boxSizing: "border-box" });
    Object.assign(svg.style, { display: "block", maxWidth: "none", maxHeight: "none" });

    const controller = new AbortController();
    const pointers = new Map();
    const defaultZoom = Math.max(.5, Math.min(5, initialZoom));
    let zoom = defaultZoom;
    let painted;
    let midpoint;
    const center = () => ({ x: viewport.clientWidth / 2, y: viewport.clientHeight / 2 });
    const position = (x, y) => {
      const bounds = viewport.getBoundingClientRect();
      return { x: x - bounds.left - viewport.clientLeft, y: y - bounds.top - viewport.clientTop };
    };

    function paint() {
      const width = viewport.clientWidth;
      const height = viewport.clientHeight;
      const fit = Math.min(width / drawingWidth, height / drawingHeight, 1);
      const scale = fit * zoom;
      const svgWidth = drawingWidth * scale;
      const svgHeight = drawingHeight * scale;
      const stageWidth = Math.max(width, Math.ceil(svgWidth));
      const stageHeight = Math.max(height, Math.ceil(svgHeight));
      stage.style.width = `${stageWidth}px`;
      stage.style.height = `${stageHeight}px`;
      svg.style.width = `${svgWidth}px`;
      svg.style.height = `${svgHeight}px`;
      painted = { scale, x: (stageWidth - svgWidth) / 2, y: (stageHeight - svgHeight) / 2 };
      midpoint = { x: width / 2, y: height / 2 };
    }

    function zoomAt(next, before, after = before) {
      const prior = painted;
      const x = viewport.scrollLeft + before.x - prior.x;
      const y = viewport.scrollTop + before.y - prior.y;
      zoom = Math.max(.5, Math.min(5, next));
      paint();
      if (prior.scale === 0) return;
      viewport.scrollLeft = painted.x + x * painted.scale / prior.scale - after.x;
      viewport.scrollTop = painted.y + y * painted.scale / prior.scale - after.y;
    }

    function on(name, handler, options) {
      viewport.addEventListener(name, handler, { signal: controller.signal, ...options });
    }

    paint();
    const resize = new ResizeObserver(() => zoomAt(zoom, midpoint, center()));
    resize.observe(viewport);
    on("wheel", (event) => {
      if (!event.deltaY) return;
      event.preventDefault();
      const pixels = event.deltaY * (event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? viewport.clientHeight : 1);
      zoomAt(zoom * Math.exp(-Math.max(-160, Math.min(160, pixels)) / 300), position(event.clientX, event.clientY));
    }, { passive: false });

    on("pointerdown", (event) => {
      if (event.button > 1 || pointers.size >= 2 || event.target.closest("a,button")) return;
      const point = position(event.clientX, event.clientY);
      pointers.set(event.pointerId, { ...point, middle: event.button === 1 });
      viewport.setPointerCapture(event.pointerId);
      viewport.style.cursor = "grabbing";
      if (event.button === 1) event.preventDefault();
    });
    on("pointermove", (event) => {
      const before = pointers.get(event.pointerId);
      if (!before) return;
      const after = position(event.clientX, event.clientY);
      pointers.set(event.pointerId, { ...after, middle: before.middle });
      if (pointers.size === 2) {
        const other = [...pointers.entries()].find(([id]) => id !== event.pointerId)[1];
        const previousDistance = Math.hypot(before.x - other.x, before.y - other.y);
        const distance = Math.hypot(after.x - other.x, after.y - other.y);
        if (previousDistance < 1) return;
        zoomAt(zoom * distance / previousDistance,
          { x: (before.x + other.x) / 2, y: (before.y + other.y) / 2 },
          { x: (after.x + other.x) / 2, y: (after.y + other.y) / 2 });
      } else if (before.middle) {
        zoomAt(zoom * Math.exp((before.y - after.y) / 120), before);
      } else {
        viewport.scrollLeft += before.x - after.x;
        viewport.scrollTop += before.y - after.y;
      }
    });
    for (const event of ["pointerup", "pointercancel", "lostpointercapture"]) {
      on(event, ({ pointerId }) => {
        pointers.delete(pointerId);
        if (pointers.size === 0) viewport.style.cursor = "grab";
      });
    }
    on("auxclick", (event) => { if (event.button === 1) event.preventDefault(); });
    on("keydown", (event) => {
      if (event.target !== viewport || event.ctrlKey || event.metaKey || event.altKey) return;
      const next = { "+": zoom * 1.25, "=": zoom * 1.25, "-": zoom / 1.25, "0": defaultZoom }[event.key];
      if (!next) return;
      event.preventDefault();
      zoomAt(next, center());
      if (event.key === "0") viewport.scrollTo(0, 0);
    });

    return () => {
      controller.abort();
      resize.disconnect();
      if (stage.parentNode === viewport) stage.replaceWith(svg);
      [viewport, svg].forEach((element, index) => {
        for (const [name, value] of originalAttributes[index]) {
          if (value === null) element.removeAttribute(name);
          else element.setAttribute(name, value);
        }
      });
    };
  },
};
