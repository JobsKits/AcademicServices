import { readFileSync, writeFileSync } from "node:fs";

const platforms = ["MacOS", "Windows", "Ubuntu", "Debian", "RockyLinux", "AlibabaCloudLinux", "Alpine", "FreeBSD"];
const deployment = new URL("../../部署/", import.meta.url);
const output = new URL("部署流程阅读版.html", deployment);
const markers = /<!-- BEGIN DEPLOYMENT DIAGRAMS -->[\s\S]*?<!-- END DEPLOYMENT DIAGRAMS -->/;

const sections = platforms.map((platform) => {
    const filename = `${platform}/README.md`;
    const markdown = readFileSync(new URL(filename, deployment), "utf8");
    const afterHeading = markdown.split('id="deployment-flow"')[1];
    const flowSection = afterHeading?.split(/^#{2,6} /m)[0];
    const diagram = flowSection?.match(/^```mermaid[^\S\n]*\n([\s\S]*?)^```[^\S\n]*$/m)?.[1];
    if (!diagram) {
        throw new Error(`部署说明缺少 Mermaid 流程图：${filename}`);
    }
    const escaped = diagram.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");
    return `    <section id="${platform}">
        <h2>${platform}</h2>
        <p><a href="./${filename}#deployment-flow">部署步骤原稿</a> · <a href="./${platform}/代码地图/代码地图阅读版.html">本平台代码地图</a></p>
        <pre class="mermaid">${escaped}</pre>
    </section>`;
});
const navigation = platforms.map((platform) => `<a href="#${platform}">${platform}</a>`).join("\n        ");
const block = `<!-- BEGIN DEPLOYMENT DIAGRAMS -->
    <nav aria-label="操作系统">
        ${navigation}
    </nav>
${sections.join("\n")}
    <!-- END DEPLOYMENT DIAGRAMS -->`;

const html = readFileSync(output, "utf8");
if (!markers.test(html)) {
    throw new Error("阅读版缺少部署流程图同步标记。");
}
const updated = html.replace(markers, () => block);
if (process.argv.includes("--check")) {
    if (updated !== html) {
        throw new Error("部署流程阅读版需要同步。");
    }
} else if (updated !== html) {
    writeFileSync(output, updated);
}
