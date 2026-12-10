// Renders the approved Dakin wordmark, its D and the app icon into the asset
// catalogue, keeping Session's asset names so no code has to change.
// The wordmark SVG is AHMED's approved drawing, used exactly as given.
// Run from the repository root: node Scripts/dakin/brand.js
// Needs Playwright with Chromium.

const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const ASSETS = "Session/Meta/Images.xcassets";

// Approved wordmark, 282x40, verbatim (only sized to fill its box).
const WORDMARK = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 282 40" width="100%" height="100%"><defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="282" y2="0"><stop offset="0" stop-color="#5CF2C2"/><stop offset="1" stop-color="#0EA37A"/></linearGradient></defs><g fill="url(#g)"><rect x="0" y="0" width="7" height="40"/><rect x="144" y="0" width="7" height="40"/><rect x="206" y="0" width="7" height="40"/><rect x="230" y="0" width="7" height="40"/><rect x="275" y="0" width="7" height="40"/><polygon points="230,0 239,0 270,40 261,40"/></g><g fill="none" stroke="url(#g)" stroke-width="7" stroke-miterlimit="10"><path d="M13 3.5 H34 A16.5 16.5 0 0 1 34 36.5 H13"/><path d="M66 40 L94 5 L105.5 19.4"/><path d="M110.5 25.6 L122 40"/><path d="M187 2 L149 22"/><path d="M168 25 L187 38"/></g></svg>`;

// The D from the same drawing (bar plus arc, 54x40) with the same mint gradient.
const D_MARK = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 54 40" width="100%" height="100%"><defs><linearGradient id="d" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="54" y2="0"><stop offset="0" stop-color="#5CF2C2"/><stop offset="1" stop-color="#0EA37A"/></linearGradient></defs><rect x="0" y="0" width="7" height="40" fill="url(#d)"/><path d="M13 3.5 H34 A16.5 16.5 0 0 1 34 36.5 H13" fill="none" stroke="url(#d)" stroke-width="7" stroke-miterlimit="10"/></svg>`;

// The same D in one flat colour, for the middle of QR codes (the app tints it).
const D_FLAT = D_MARK.replace(/url\(#d\)/g, "#FFFFFF");

// Session's shield (recovery password) redrawn with the D inside, in white like the original.
const SHIELD = "M54 4 L102 21 V60 C102 94 81 114 54 124 C27 114 6 94 6 60 V21 Z";
const D_INNER = `<g transform="translate(28 45) scale(0.96)"><rect x="0" y="0" width="7" height="40"/><path d="M13 3.5 H34 A16.5 16.5 0 0 1 34 36.5 H13" fill="none" stroke-width="7"/></g>`;
const SHIELD_FILLED = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 128" width="100%" height="100%"><defs><mask id="m"><path d="${SHIELD}" fill="#fff"/><g fill="#000" stroke="#000">${D_INNER}</g></mask></defs><rect width="108" height="128" fill="#FFFFFF" mask="url(#m)"/></svg>`;
const SHIELD_OUTLINE = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 128" width="100%" height="100%"><path d="${SHIELD}" fill="none" stroke="#FFFFFF" stroke-width="9" stroke-linejoin="round"/><g fill="#FFFFFF" stroke="#FFFFFF">${D_INNER}</g></svg>`;

async function render(page, svg, w, h, file, { background = "transparent", inset = 0 } = {}) {
  await page.setViewportSize({ width: w, height: h });
  await page.setContent(
    `<html><body style="margin:0;width:${w}px;height:${h}px;background:${background};display:flex;align-items:center;justify-content:center"><div style="width:${w - 2 * inset}px;height:${h - 2 * inset}px">${svg}</div></body></html>`,
  );
  await page.screenshot({
    path: file,
    omitBackground: background === "transparent",
    clip: { x: 0, y: 0, width: w, height: h },
  });
  console.log("wrote", file);
}

// Renders one image set at @1x, @2x and @3x and rewrites its Contents.json.
async function imageSet(page, svg, dir, base, w, h) {
  for (const f of fs.readdirSync(dir)) if (f !== "Contents.json") fs.unlinkSync(path.join(dir, f));
  const names = [1, 2, 3].map((s) => (s === 1 ? `${base}.png` : `${base}@${s}x.png`));
  for (const [i, name] of names.entries()) {
    const s = i + 1;
    await render(page, svg, w * s, h * s, path.join(dir, name));
  }
  const images = names.map((filename, i) => ({ filename, idiom: "universal", scale: `${i + 1}x` }));
  fs.writeFileSync(
    path.join(dir, "Contents.json"),
    JSON.stringify({ images, info: { author: "xcode", version: 1 } }, null, 2) + "\n",
  );
}

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();

  // Wordmark at the drawing's own proportions (282:40), 22pt high in the app.
  await imageSet(page, WORDMARK, path.join(ASSETS, "Session/SessionHeading.imageset"), "heading", 155, 22);

  // The D replaces Session's logo glyph, at the D's own proportions (54:40).
  for (const [set, w, h] of [
    ["SessionGreen64", 86, 64],
    ["SessionGreen32", 43, 32],
  ]) {
    await imageSet(page, D_MARK, path.join(ASSETS, `Session/${set}.imageset`), set, w, h);
  }

  // The QR centre logo: Session draws this tinted like the code itself.
  await imageSet(page, D_FLAT, path.join(ASSETS, "Session/SessionWhite40.imageset"), "SessionWhite40", 54, 40);

  // Small D used as the avatar for Session's own system account.
  await imageSet(page, D_FLAT, path.join(ASSETS, "Session/SessionWhite16.imageset"), "SessionWhite16", 22, 16);
  await imageSet(page, D_FLAT, path.join(ASSETS, "Session/SessionWhite24.imageset"), "SessionWhite24", 32, 24);

  // Shields keep Session's sizes (the PDFs are replaced by PNGs).
  await imageSet(page, SHIELD_FILLED, path.join(ASSETS, "Session/SessionShieldFilled.imageset"), "SessionShieldFilled", 108, 128);
  await imageSet(page, SHIELD_OUTLINE, path.join(ASSETS, "Session/SessionShield.imageset"), "SessionShield", 17, 20);

  // App icon: white background, mint D in the middle. Xcode makes every size from it.
  await render(page, D_MARK, 1024, 1024, path.join(ASSETS, "AppIcons/AppIcon.appiconset/Icon-1024.png"), {
    background: "#FFFFFF",
    inset: 262,
  });

  await browser.close();
})();
