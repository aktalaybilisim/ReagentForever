// Runs the scenarios in a fake game (game.lua), once for each client: %DIR% is the addon folder, %FILES% the Lua files
// its TOC loads there, in order, %ADDON% the folder name, %PROJECT% the client's WOW_PROJECT_ID. An error() fails the run
// (exit 1).
const fs = require("fs");
const path = require("path");
const { lua, lauxlib, lualib, to_luastring } = require("fengari");
const luaFiles = require("./toc");

const dir = process.argv[2].replace(/\\/g, "/");
const addonName = path.basename(path.resolve(dir));
const game = fs.readFileSync(path.join(__dirname, "game.lua"), "utf8");
const lines = game.split("\n").length;
let failed = false;

for (const [title, scenarios, type, project] of [
	["WoW Forever", "sim.lua", "camelot", 18],
	["Retail", "sim_retail.lua", "mainline", 1],
]) {
	console.log("\n== " + title);
	const files = "{ " + luaFiles(dir, type).map((f) => JSON.stringify(f)).join(", ") + " }";
	const L = lauxlib.luaL_newstate();
	lualib.luaL_openlibs(L);
	const src = (game + "\n" + fs.readFileSync(path.join(__dirname, scenarios), "utf8"))
		.split('"%DIR%"').join(JSON.stringify(dir))
		.split("%FILES%").join(files)
		.split('"%ADDON%"').join(JSON.stringify(addonName))
		.split("%PROJECT%").join(project);
	if (lauxlib.luaL_loadbuffer(L, to_luastring(src), null, to_luastring("@game.lua + " + scenarios)) !== 0 || lua.lua_pcall(L, 0, 0, 0) !== 0) {
		console.log("LUA ERROR: " + lua.lua_tojsstring(L, -1) + "\n(" + scenarios + " starts at line " + (lines + 1) + ")");
		failed = true;
	}
}
process.exit(failed ? 1 : 0);
