// Developer-only asset generator. No npm dependencies are linked to the app.
// npm install --no-save --prefix .build/icon-render @resvg/resvg-js@2.6.2
// node Design/render-icons.cjs   (requires ImageMagick for opaque PNG export)
const fs = require('node:fs')
const path = require('node:path')
const { execFileSync } = require('node:child_process')
const { Resvg } = require('../.build/icon-render/node_modules/@resvg/resvg-js')

const svg = fs.readFileSync(path.join(__dirname, 'Icon.svg'), 'utf8')
const out = path.join(__dirname, '..', 'App', 'Assets.xcassets')
function render(name, source, width) {
  const png = new Resvg(source, {
    fitTo: { mode: 'width', value: width }, font: { loadSystemFonts: false }
  }).render().asPng()
  fs.writeFileSync(path.join(out, name), png)
}

render('Brand.imageset/Brand.png', svg, 264)
const icons = 'AppIcon.appiconset/'
const manifest = JSON.parse(fs.readFileSync(path.join(out, icons, 'Contents.json')))
for (const item of manifest.images) {
  if (item.platform === 'ios') {
    // iOS masks the corners. Supply an opaque square with no alpha channel.
    render(icons + item.filename, svg.replace('rx="225"', 'rx="0"'), 1024)
    const file = path.join(out, icons, item.filename)
    execFileSync('magick', [file, '-alpha', 'off', '-strip', 'PNG24:' + file])
  } else if (item.idiom === 'mac') {
    const width = parseInt(item.size) * parseInt(item.scale)
    let padded = svg.replace('0 0 1024 1024', '-122 -122 1268 1268')
    // Keep the photo and check legible at menu / Finder sizes.
    if (width <= 64) {
      padded = padded.replace(/<path id="(?:back|smallStar)"[^>]*\/>/g, '')
        .replace('scale(.976) translate(-98 -98)', 'translate(512 512) scale(1.15) translate(-627 -570)')
        .replace('stroke-width="30"', 'stroke-width="42"')
        .replace('stroke-width="25"', 'stroke-width="32"')
        .replace('stroke-width="23"', 'stroke-width="30"')
    }
    render(icons + item.filename, padded, width)
  }
}
