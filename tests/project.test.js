const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const requiredPages = [
    "frontend/index.html",
    "frontend/pages/login/index.html",
    "frontend/pages/dashboard/index.html",
    "frontend/pages/farmers/index.html",
    "frontend/pages/harvest/index.html"
];

test("All required application pages exist", () => {
    for (const page of requiredPages) {
        const fullPath = path.join(process.cwd(), page);
        assert.ok(fs.existsSync(fullPath), `Missing required page: ${page}`);
    }
});

test("All required application pages contain HTML content", () => {
    for (const page of requiredPages) {
        const content = fs.readFileSync(
            path.join(process.cwd(), page),
            "utf8"
        );

        assert.ok(content.includes("<html"), `${page} has no HTML element`);
        assert.ok(content.includes("</html>"), `${page} is incomplete`);
    }
});
