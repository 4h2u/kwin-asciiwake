#!/usr/bin/env node
/* Both video pickers must show animated GIFs in their default filter. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")

const ui = path.join(__dirname, "org.fj.asciiwake", "contents", "ui")
const settings = fs.readFileSync(path.join(ui, "settings.qml"), "utf8")
const config = fs.readFileSync(path.join(ui, "config.qml"), "utf8")
const videoFilter = /Video[^"]*\(\*[^)]*\.gif[^)]*\)/
assert.match(settings, videoFilter, "settings video chooser rejects GIFs")
assert.match(config, videoFilter, "config video chooser rejects GIFs")
console.log("Both video choosers accept animated GIFs OK")
