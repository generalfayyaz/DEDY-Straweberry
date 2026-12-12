const fs = require("node:fs");
const path = require("node:path");

const source = path.join(__dirname, "..", "frontend");
const output = path.join(__dirname, "..", "dist");

if (!fs.existsSync(path.join(source, "index.html"))) {
    throw new Error("Frontend entry point is missing.");
}

if (fs.existsSync(output)) {
    fs.rmSync(output, { recursive: true, force: true });
}

fs.cpSync(source, output, { recursive: true });

console.log("Build completed successfully.");
console.log(`Output directory: ${output}`);
