// The addon's Lua files in load order, from <dir>/<folder>.toc (lines that are not "##" metadata).
// A file can be for some games only: "Data\\Forever.lua [AllowLoadGameType camelot]", "[ExcludeLoadGameType camelot]".
// An .xml line stands for the Lua files it loads (<Script file="..."/>, <Include file="..."/>, paths from its folder).
// luaFiles(dir) gives all of them, luaFiles(dir, "camelot") what WoW Forever loads, luaFiles(dir, "mainline") Retail.
const fs = require("fs");
const path = require("path");

function fromXml(dir, file, out) {
	const xml = fs.readFileSync(path.join(dir, file), "utf8");
	for (const m of xml.matchAll(/<(Script|Include)\s+file\s*=\s*["']([^"']+)["']/gi)) {
		const f = path.posix.join(path.posix.dirname(file), m[2].replace(/\\/g, "/"));
		if (/\.lua$/i.test(f)) out.push(f);
		else if (/\.xml$/i.test(f)) fromXml(dir, f, out);
	}
}

module.exports = function luaFiles(dir, game) {
	const name = path.basename(path.resolve(dir));
	const toc = fs.readFileSync(path.join(dir, name + ".toc"), "utf8").replace(/^\uFEFF/, "");
	const out = [];
	for (const line of toc.split(/\r?\n/)) {
		const m = line.trim().match(/^([^#\[][^\[]*\.(?:lua|xml))\s*(.*)$/i);
		if (!m) continue;
		let loads = true;
		for (const [, word, list] of m[2].matchAll(/\[\s*(\w+)\s+([^\]]+)\]/g)) {
			if (word !== "AllowLoadGameType" && word !== "ExcludeLoadGameType") throw new Error("toc.js does not know " + word);
			const named = list.split(/[\s,]+/).includes(game);
			if (game && named !== (word === "AllowLoadGameType")) loads = false;
		}
		const file = m[1].replace(/\\/g, "/");
		if (loads && /\.xml$/i.test(file)) fromXml(dir, file, out);
		else if (loads) out.push(file);
	}
	return out;
};
