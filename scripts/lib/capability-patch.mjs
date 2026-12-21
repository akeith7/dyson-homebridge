// Reads and extends the list of Dyson firmware capabilities that
// matterbridge-dyson-robot accepts in the MyDyson device list (manifest).
// The plugin rejects the whole list if a device reports a capability it
// doesn't know, which happens when Dyson ships new firmware.
//
// Usage:
//   node capability-patch.mjs <plugin-dir> unknown NAME...   Print the names the plugin doesn't accept
//   node capability-patch.mjs <plugin-dir> add NAME...       Add names (backs up the files first)
//   node capability-patch.mjs <plugin-dir> revert            Restore the backed-up files
//
// It edits text only and never runs the plugin's code.
import fs from 'node:fs';
import path from 'node:path';

const BACKUP_SUFFIX = '.kit-backup';
const NAME_RE = /^[A-Za-z0-9]+$/;

// The checker the plugin validates with, and its plain enum.
const FILES = [
    {
        file:   'dist/ti/dyson-cloud-types-ti.js',
        block:  /export const DysonManifestCapability = t\.enumtype\(\{\n([\s\S]*?)\n\}\);/,
        value:  /:\s*"([^"]+)"/g,
        line:   (name) => `    "${name}": "${name}",`
    },
    {
        file:   'dist/dyson-cloud-types.js',
        block:  /\(function \(DysonManifestCapability\) \{\n([\s\S]*?)\n\}\)\(DysonManifestCapability/,
        value:  /\]\s*=\s*"([^"]+)";/g,
        line:   (name) => `    DysonManifestCapability["${name}"] = "${name}";`
    }
];

function fail(message) {
    console.error(message);
    process.exit(2);
}

function read(pluginDir, spec) {
    const file = path.join(pluginDir, spec.file);
    let text;
    try {
        text = fs.readFileSync(file, 'utf8');
    } catch {
        fail(`Can't read ${file}. Is matterbridge-dyson-robot installed there?`);
    }
    const match = spec.block.exec(text);
    if (!match) fail(`${spec.file} doesn't look as expected, so nothing was changed. The plugin may have changed how it checks capabilities.`);
    const values = new Set([...match[1].matchAll(spec.value)].map(m => m[1]));
    return { file, text, match, values };
}

function checkNames(names) {
    const bad = names.filter(name => !NAME_RE.test(name));
    if (bad.length) fail(`Not a capability name: ${bad.join(', ')}`);
    if (!names.length) fail('Give at least one capability name.');
}

const [pluginDir, command, ...names] = process.argv.slice(2);
if (!pluginDir || !command) fail('Usage: capability-patch.mjs <plugin-dir> unknown|add|revert [NAME...]');

switch (command) {
case 'unknown': {
    checkNames(names);
    const { values } = read(pluginDir, FILES[0]);
    for (const name of [...new Set(names)]) {
        if (!values.has(name)) console.log(name);
    }
    break;
}
case 'add': {
    checkNames(names);
    // Read and check both files before changing either.
    const files = FILES.map(spec => ({ spec, ...read(pluginDir, spec) }));
    for (const { spec, file, text, match, values } of files) {
        const missing = [...new Set(names)].filter(name => !values.has(name));
        if (!missing.length) {
            console.log(`${spec.file}: already accepts ${names.join(', ')}`);
            continue;
        }
        if (!fs.existsSync(file + BACKUP_SUFFIX)) fs.copyFileSync(file, file + BACKUP_SUFFIX);
        // Each entry line ends with its own "," or ";", so new lines go
        // straight after the last entry.
        const at = match.index + match[0].indexOf(match[1]) + match[1].length;
        const insert = '\n' + missing.map(spec.line).join('\n');
        fs.writeFileSync(file, text.slice(0, at) + insert + text.slice(at));
        console.log(`${spec.file}: added ${missing.join(', ')}`);
    }
    break;
}
case 'revert': {
    let restored = 0;
    for (const spec of FILES) {
        const file = path.join(pluginDir, spec.file);
        if (fs.existsSync(file + BACKUP_SUFFIX)) {
            fs.renameSync(file + BACKUP_SUFFIX, file);
            console.log(`${spec.file}: restored`);
            restored++;
        }
    }
    if (!restored) console.log('Nothing to restore: the plugin files are unpatched.');
    break;
}
default:
    fail(`Unknown command: ${command}`);
}
