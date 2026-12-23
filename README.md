# Tiplus, démonstration

L'appli d'un commerce de quartier : commande à l'avance, carte de fidélité, fournées, stories, assistant.
Site statique (aucune étape de construction) et cinq petites fonctions serverless. Hébergement prévu : Vercel.

La boulangerie présentée est réelle, mais **cette démonstration n'est pas officielle** : elle n'a ni commandé, ni validé cette appli.
Les pages demandent donc aux moteurs de recherche de ne pas les indexer (`noindex`).

## Contenu

| Fichier | Rôle |
| --- | --- |
| `index.html` | L'appli entière |
| `sw.js`, `manifest.webmanifest`, `version.json` | Installation, hors connexion, annonce des mises à jour |
| `api/chat.js` | Malo, l'assistant (API Anthropic) |
| `api/contact.js` | Formulaire de contact et renonciation au contrat (Resend) |
| `api/c.js` | Adresse courte d'une boutique, `/c/ma-boutique` : nom et photo pour les aperçus de lien, puis ouverture de l'appli |
| `api/e.js`, `partage-*.jpg` | Lien d'un essai, `/essai/boulangerie?nom=…`, avec son aperçu |
| `api/manifest.js` | Nom et icône de chaque boutique pour l'écran d'accueil, et ceux du comptoir |
| `icones/` | Icônes du comptoir et icône par défaut d'une boutique |
| `mentions-legales/`, `conditions-vente/`… | Pages légales, aide et contact, avec une adresse directe |
| `vercel.json` | En-têtes de sécurité et durée de cache |
| `lecteur-qr.js` | Lecture du code affiché en caisse, chargée au premier scan (projet libre `qr`) |
| `photos/` | Photos d'exemple (Unsplash, Pexels, Wikimedia Commons), en grand et en vignettes (`s/`). `une-*.webp` : la grande photo de l'accueil. `vapeur-*.webp` : la vapeur de la fournée |
| `inc/`, `bz/`, `captures/`, `raccourcis/`, `splash/` | Images |

## Avant la mise en vente

1. **Identité** : nom ou raison sociale, statut, adresse, SIRET, TVA, téléphone, e-mail, directeur de la publication. Tant qu'ils manquent, les pages affichent « à compléter ».
2. **Médiateur de la consommation** : en choisir un, puis indiquer son nom, son adresse et son site.
3. **Pour chaque boutique** : SIRET, contact, médiateur, allergènes réels, prix, numéro de téléphone.
4. **Encadré officiel sur les garanties** dans les conditions de vente.
5. **Relecture** des textes par un professionnel du droit.
6. **Paiement en ligne** : la démonstration n'encaisse rien. Il faut un prestataire (Stripe, SumUp…) et un compte par boutique.
7. **Comptes commerçants** : la base de données, le compte, l'envoi des photos, les commandes au comptoir, la carte de fidélité vérifiée et les notifications sont écrits et testés. Il reste à ouvrir la base (Supabase, à Paris) et à renseigner son adresse. Tant que ce n'est pas fait, rien ne part du téléphone.
8. **Photos d'exemple** : une vraie boutique n'affiche que les siennes. Celles de la démonstration sont listées dans `photos/CREDITS.md`.
9. Retirer `noindex` (dans `index.html` et `vercel.json`) quand l'appli porte le nom d'un vrai client.

## Essayer avec une vraie boutique

`/essayer` ouvre l'essai commerçant : métier, nom, horaires, prix, et le comptoir s'ouvre avec une première commande. Tout reste sur le téléphone.
Dans « Réglages » du comptoir, « Envoyer cet essai » prépare un lien au nom de la boutique, avec ses prix : `/essai/boulangerie?nom=…&ville=…`. Dans un message, l'aperçu montre le nom de la boutique. Rien n'est enregistré, tout est dans l'adresse.

## Réglages Vercel (Settings > Environment Variables)

| Variable | Pour |
| --- | --- |
| `ANTHROPIC_API_KEY` | Réponses de Malo aux questions libres |
| `RESEND_API_KEY`, `CONTACT_TO`, `CONTACT_FROM` | Réception des messages du formulaire |

Sans elles, l'appli fonctionne : Malo garde ses réponses locales, et le formulaire dit que le message n'est pas parti.

## Publier une nouvelle version

Changer le numéro dans `version.json` **et** la constante `C` de `sw.js`. Les téléphones qui ont l'appli ouverte proposent alors « Actualiser ».
