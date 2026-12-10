// Renders the Dakin wordmark, the app mark and the app icon into the asset
// catalogue, keeping Session's asset names so no code has to change.
// Run from the repository root: node Scripts/dakin/brand.js
// Needs Playwright with Chromium.

const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const ASSETS = "Session/Meta/Images.xcassets";

// Approved wordmark, 282x40. The letter shapes are AHMED's drawing, unchanged; it is drawn
// in flat white so the app can tint it (#E6FF00 in dark, #000000 in light).
const WORDMARK = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 282 40" width="100%" height="100%"><g fill="#FFFFFF"><rect x="0" y="0" width="7" height="40"/><rect x="144" y="0" width="7" height="40"/><rect x="206" y="0" width="7" height="40"/><rect x="230" y="0" width="7" height="40"/><rect x="275" y="0" width="7" height="40"/><polygon points="230,0 239,0 270,40 261,40"/></g><g fill="none" stroke="#FFFFFF" stroke-width="7" stroke-miterlimit="10"><path d="M13 3.5 H34 A16.5 16.5 0 0 1 34 36.5 H13"/><path d="M66 40 L94 5 L105.5 19.4"/><path d="M110.5 25.6 L122 40"/><path d="M187 2 L149 22"/><path d="M168 25 L187 38"/></g></svg>`;

// App mark: AHMED's icon (a D shaped like a chat bubble with two dots), traced from his
// 1024x1024 file (Scripts/dakin/app-icon.png) so it can also be drawn flat inside the app.
const FLUO = "#E6FF00";
const BUBBLE_PATH =
  "M256 145 H505 A311 311 0 0 1 505 767 H368 L212 878 L256 745 Z" +
  " M350 456 a50 50 0 1 0 100 0 a50 50 0 1 0 -100 0 Z M484 456 a50 50 0 1 0 100 0 a50 50 0 1 0 -100 0 Z";
const BUBBLE = (ink) => `<path d="${BUBBLE_PATH}" fill="${ink}" fill-rule="evenodd"/>`;
const ICON_SVG = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="100%" height="100%"><rect width="1024" height="1024" fill="${FLUO}"/>${BUBBLE("#000000")}</svg>`;
const ROUNDED_ICON = ICON_SVG.replace('<rect width="1024" height="1024"', '<rect width="1024" height="1024" rx="225"');

// The flat mark, white, for places Session tints (QR centre, small avatars).
const MARK_FLAT = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="200 133 628 757" width="100%" height="100%">${BUBBLE("#FFFFFF")}</svg>`;

// Session's shield (recovery password) redrawn with the mark inside, white like the original.
const SHIELD = "M54 4 L102 21 V60 C102 94 81 114 54 124 C27 114 6 94 6 60 V21 Z";
const MARK_INNER = (ink) => `<g transform="translate(54 66) scale(0.075) translate(-514 -511)">${BUBBLE(ink)}</g>`;
const SHIELD_FILLED = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 128" width="100%" height="100%"><defs><mask id="m"><path d="${SHIELD}" fill="#fff"/>${MARK_INNER("#000")}</mask></defs><rect width="108" height="128" fill="#FFFFFF" mask="url(#m)"/></svg>`;
const SHIELD_OUTLINE = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 128" width="100%" height="100%"><path d="${SHIELD}" fill="none" stroke="#FFFFFF" stroke-width="9" stroke-linejoin="round"/>${MARK_INNER("#FFFFFF")}</svg>`;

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

  // Session's logo glyph (onboarding and nav bar) becomes the rounded app icon.
  for (const [set, w, h] of [
    ["SessionGreen64", 64, 64],
    ["SessionGreen32", 32, 32],
  ]) {
    await imageSet(page, ROUNDED_ICON, path.join(ASSETS, `Session/${set}.imageset`), set, w, h);
  }

  // The QR centre logo and small avatars: Session tints these like the text around them.
  await imageSet(page, MARK_FLAT, path.join(ASSETS, "Session/SessionWhite40.imageset"), "SessionWhite40", 36, 40);
  await imageSet(page, MARK_FLAT, path.join(ASSETS, "Session/SessionWhite16.imageset"), "SessionWhite16", 15, 16);
  await imageSet(page, MARK_FLAT, path.join(ASSETS, "Session/SessionWhite24.imageset"), "SessionWhite24", 22, 24);

  // Shields keep Session's sizes.
  await imageSet(page, SHIELD_FILLED, path.join(ASSETS, "Session/SessionShieldFilled.imageset"), "SessionShieldFilled", 108, 128);
  await imageSet(page, SHIELD_OUTLINE, path.join(ASSETS, "Session/SessionShield.imageset"), "SessionShield", 17, 20);

  // App icon: AHMED's file as given (1024x1024, opaque). Xcode makes every size from it.
  fs.copyFileSync("Scripts/dakin/app-icon.png", path.join(ASSETS, "AppIcons/AppIcon.appiconset/Icon-1024.png"));

  // Check the trace against his file.
  await render(page, ICON_SVG, 1024, 1024, "/tmp/dakin-icon-trace.png", { background: FLUO });

  await browser.close();
})();
