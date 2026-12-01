-- Ombres du corps de la Mort (#86) : un morceau caché ne projette plus d'ombre, un morceau visible retrouve la valeur
-- d'origine du modèle (`Void`, `HemSmokeArea` : `castShadow: false` au manifeste), jamais un `true` forcé.
local ShadowMemory = {}

-- Cette méthode permet de relever la valeur d'origine de CastShadow d'une pièce lorsqu'elle est écrite pour la première
-- fois ; les écritures suivantes gardent la valeur relevée. Renvoie l'origine mémorisée.
function ShadowMemory.remember(memory: { [any]: boolean }, part: any, current: boolean): boolean
	if memory[part] == nil then
		memory[part] = current
	end
	return memory[part]
end

-- Cette méthode permet de donner le CastShadow à appliquer lorsque la transparence locale d'une pièce change :
-- `false` une fois cachée (transparence 1), sinon l'origine mémorisée.
function ShadowMemory.resolve(origin: boolean, transparency: number): boolean
	return origin and transparency < 1
end

return ShadowMemory
