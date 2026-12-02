# Panneau de debug (Studio seulement)

Jouer une manche seul, dans un seul Play Solo, sans commande Luau (#66). Code : `Client.DebugPanel`,
`Server.DebugPanelService`, règles `Shared.DebugPanel` ; bots qui jouent : `Server.BotDriver`, règles
`Shared.BotBrain`. Le panneau n'existe pas hors Studio (le serveur ne crée pas son événement et revérifie
`RunService:IsStudio()` à chaque demande).

## Utilisation

1. Lancer Play (F5). Le panneau est à gauche, déplié.
2. « Jouer mortel » : manche contre une Mort bot ; « Jouer la Mort » : manche contre des mortels bots. Le nombre de
   bots mortels se règle avec `-` et `+` (0 à 3 en mortel, 1 à 4 en Mort).
3. En manche, la première personne verrouille la souris : le panneau se replie en une ligne d'état. `P` le déplie et
   libère la souris ; cliquer l'autre rôle relance la manche dans ce rôle.
4. Sablier x1, x10 (manche de 8 min jouée en 48 s), x30 (16 s). « Arrêter » annule la manche et retire les bots.

## Ce que font les bots

- Mortel bot : fouille les bâtiments pièce par pièce et passe près de chaque emplacement d'objectif (la moitié sont
  dehors), aperçoit une clé à 20 studs sans mur entre eux (une clé visée le reste au passage d'une porte) et la ramasse,
  démarre la camionnette une fois les clés trouvées, file à la sortie ; lampe allumée dans le noir, éteinte à la lumière.
- Mort bot : prépare les pièges dans l'ombre les plus proches des mortels (bruit de préparation compris), attend l'ombre
  si elle est éclairée, souffle un piège armé dès qu'un mortel vivant est dans sa zone (en s'en approchant à portée de
  souffle, 24 studs), fauche les agonisants (portée et vue de l'invite).

## Captures

| Moment | Capture |
|---|---|
| En attente, panneau déplié | ![](panneau-attente.jpg) |
| En manche (mortel), panneau déplié par `P` | ![](panneau-manche-deplie.jpg) |
| En manche (mortel), panneau replié après un changement de rôle | ![](panneau-manche-replie.jpg) |
| En manche (la Mort), panneau replié | ![](panneau-mort.jpg) |
| Bilan d'une manche jouée en Mort (fin au sablier) | ![](bilan-mort.jpg) |
