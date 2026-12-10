// Renders the Dakin wordmark, the D mark and the app icon into the asset
// catalogue, keeping Session's asset names so no code has to change.
// Run from the repository root: node Scripts/dakin/brand.js
// Needs Playwright with Chromium.

const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const ASSETS = "Session/Meta/Images.xcassets";
const MINT = ["#5CF2C2", "#0EA37A"]; // brand gradient: mint to deeper green
const ICON_BG = ["#FFFFFF", "#D7FFF0", "#5CF2C2"]; // "Na'na" app colour
const INK = "#0A0E14";

// Letters are 100 units high with 24-unit strokes. A horizontal gap through
// every letter gives the broken-letter look.
const GAP = { y: 46, h: 8 };
const LETTERS = {
  D: { w: 130, d: "M0 0H80A50 50 0 0 1 80 100H0Z M24 24V76H80A26 26 0 0 0 80 24Z" },
  A: { w: 140, d: "M0 100L55 0H85L140 100H113L70 22L27 100Z" },
  K: { w: 125, d: "M0 0H24V100H0Z M24 42L92 0H125L24 76Z M56 52L125 100H92L40 64Z" },
  I: { w: 24, d: "M0 0H24V100H0Z" },
  N: { w: 130, d: "M0 0H24V100H0Z M106 0H130V100H106Z M0 0H30L130 100H100Z" },
};
const SPACING = 30;

function word(text) {
  let x = 0;
  const parts = [];
  for (const ch of text) {
    const l = LETTERS[ch];
    parts.push(`<path transform="translate(${x} 0)" d="${l.d}" fill-rule="evenodd"/>`);
    x += l.w + SPACING;
  }
  return { width: x - SPACING, paths: parts.join("") };
}

function gradient(id, stops, x2 = "1", y2 = "0") {
  const s = stops
    .map((c, i) => `<stop offset="${i / (stops.length - 1)}" stop-color="${c}"/>`)
    .join("");
  return `<linearGradient id="${id}" x1="0" y1="0" x2="${x2}" y2="${y2}">${s}</linearGradient>`;
}

// The letters, cut by the gap, used as a mask over one fill so a gradient
// runs across the whole word rather than restarting in each letter.
function markSvg(text, w, h, fill, defs = "", background = "") {
  const { width, paths } = word(text);
  const scale = Math.min(w / width, h / 100);
  const ox = (w - width * scale) / 2;
  const oy = (h - 100 * scale) / 2;
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">
  <defs>${defs}
    <mask id="shape" maskUnits="userSpaceOnUse" x="0" y="0" width="${w}" height="${h}">
      <g transform="translate(${ox} ${oy}) scale(${scale})">
        <g fill="#fff">${paths}</g>
        <rect y="${GAP.y}" width="${width}" height="${GAP.h}" fill="#000"/>
      </g>
    </mask>
  </defs>${background}
  <rect width="${w}" height="${h}" fill="${fill}" mask="url(#shape)"/>
</svg>`;
}

async function render(page, svg, w, h, file, transparent) {
  await page.setViewportSize({ width: w, height: h });
  await page.setContent(
    `<html><body style="margin:0;background:${transparent ? "transparent" : "#fff"}">${svg}</body></html>`,
  );
  await page.screenshot({ path: file, omitBackground: transparent, clip: { x: 0, y: 0, width: w, height: h } });
  console.log("wrote", file);
}

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const mint = gradient("mint", MINT);

  // Top-bar wordmark: same 222x30 box as Session's heading.
  const heading = path.join(ASSETS, "Session/SessionHeading.imageset");
  for (const f of fs.readdirSync(heading)) if (f !== "Contents.json") fs.unlinkSync(path.join(heading, f));
  for (const s of [1, 2, 3]) {
    const name = s === 1 ? "heading.png" : `heading@${s}x.png`;
    await render(page, markSvg("DAKIN", 222 * s, 30 * s, "url(#mint)", mint), 222 * s, 30 * s, path.join(heading, name), true);
  }
  fs.writeFileSync(
    path.join(heading, "Contents.json"),
    JSON.stringify(
      {
        images: [1, 2, 3].map((s) => ({
          filename: s === 1 ? "heading.png" : `heading@${s}x.png`,
          idiom: "universal",
          scale: `${s}x`,
        })),
        info: { author: "xcode", version: 1 },
      },
      null,
      2,
    ) + "\n",
  );

  // The D mark replaces Session's logo glyph at its original sizes.
  for (const [set, w, h] of [
    ["SessionGreen64", 57, 64],
    ["SessionGreen32", 29, 32],
  ]) {
    for (const s of [1, 2, 3]) {
      const name = s === 1 ? `${set}.png` : `${set}@${s}x.png`;
      const dir = path.join(ASSETS, `Session/${set}.imageset`);
      await render(page, markSvg("D", w * s, h * s, "url(#mint)", mint), w * s, h * s, path.join(dir, name), true);
    }
  }

  // App icon: black D on the mint gradient, no transparency.
  const bg = `<rect width="1024" height="1024" fill="url(#bg)"/>`;
  const icon = markSvg("D", 1024, 1024, INK, gradient("bg", ICON_BG, "1", "1"), bg)
    // Keep the D at about half the icon.
    .replace(/scale\(([\d.]+)\)/, () => "scale(5.2)")
    .replace(/translate\(([-\d.]+) ([-\d.]+)\)/, () => `translate(${(1024 - 130 * 5.2) / 2} ${(1024 - 100 * 5.2) / 2})`);
  await render(page, icon, 1024, 1024, path.join(ASSETS, "AppIcons/AppIcon.appiconset/Icon-1024.png"), false);

  await browser.close();
})();
