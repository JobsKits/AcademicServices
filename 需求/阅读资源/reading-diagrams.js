"use strict";

window.renderReadingDiagrams = async function renderReadingDiagrams(options = {}) {
    window.__diagramErrors = [];
    window.__renderDone = false;
    if (!window.mermaid) {
        window.__diagramErrors.push("Mermaid 渲染器未载入。");
        window.__renderDone = true;
        return;
    }

    window.mermaid.initialize({ ...options, startOnLoad: false, securityLevel: "strict" });
    for (const source of document.querySelectorAll(".mermaid")) {
        const original = source.textContent;
        let viewport;
        try {
            await window.mermaid.run({ nodes: [source] });
            const svg = source.querySelector("svg");
            if (!svg) {
                throw new Error("图表未生成 SVG。");
            }
            if (!window.JobsDiagramViewport) {
                window.__diagramErrors.push("图表缩放组件未载入。");
                continue;
            }

            let heading = source.previousElementSibling;
            while (heading && !heading.matches("h1, h2, h3, h4, h5, h6")) {
                heading = heading.previousElementSibling;
            }
            const label = heading?.querySelector("[id]")?.textContent || heading?.textContent || "流程图";
            viewport = document.createElement("div");
            viewport.className = "reading-diagram-viewport";
            viewport.setAttribute("aria-label", label);
            source.replaceWith(viewport);
            viewport.append(svg);
            window.JobsDiagramViewport.mount(viewport);
            const hint = document.createElement("p");
            hint.className = "reading-diagram-hint";
            hint.textContent = "双指捏合或滚轮缩放，拖动平移。键盘聚焦图表后，按 +、− 缩放，按 0 重置。";
            viewport.setAttribute("aria-description", hint.textContent);
            viewport.after(hint);
        } catch (error) {
            source.textContent = original;
            viewport?.replaceWith(source);
            window.__diagramErrors.push(String(error));
        }
    }
    window.__renderDone = true;
};
