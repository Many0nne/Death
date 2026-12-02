-- Point d'entrée des tests : `lune run tests/run.luau` depuis la racine du repo.
-- Exécute tous les fichiers tests/specs/*.spec.luau (chacun retourne `function(T, Loader, Lib)`) et sort en code 1
-- si un test échoue. `lune run tests/run.luau -- Farm Scatter` ne lance que les specs dont le nom contient un des mots.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Loader = require("./lib/Loader")
local Test = require("./lib/Test")

-- Aides de test passées en 3e argument aux specs (chargées par luau.load, sans require relatif)
local Lib = {}

local SPECS_DIR = "tests/specs"

-- Mots de filtre (le séparateur « -- » de lune run est ignoré)
local words = {}
for _, arg in process.args do
	if arg ~= "--" then
		table.insert(words, arg)
	end
end

local specs = {}
for _, name in fs.readDir(SPECS_DIR) do
	local wanted = #words == 0
	for _, word in words do
		wanted = wanted or string.find(name, word, 1, true) ~= nil
	end
	if string.match(name, "%.spec%.luau$") and wanted then
		table.insert(specs, name)
	end
end
table.sort(specs)
if #specs == 0 then
	print("aucune spec ne correspond à : " .. table.concat(words, " "))
	process.exit(1)
end

for _, name in specs do
	local path = SPECS_DIR .. "/" .. name
	local env = {
		Vector2 = roblox.Vector2,
		Vector3 = roblox.Vector3,
		CFrame = roblox.CFrame,
		Instance = roblox.Instance,
		Color3 = roblox.Color3,
		Enum = roblox.Enum,
	}
	local ok, err = pcall(function()
		local spec = luau.load(fs.readFile(path), { debugName = path, environment = env })()
		spec(Test, Loader, Lib)
	end)
	if not ok then
		table.insert(Test.failures, { name = path .. " (chargement)", err = tostring(err) })
	end
end

for _, failure in Test.failures do
	print("ÉCHEC  " .. failure.name .. "\n       " .. failure.err)
end
print(string.format("\n%d réussi(s), %d échec(s) sur %d spec(s)", Test.passed, #Test.failures, #specs))

process.exit(#Test.failures == 0 and 0 or 1)
