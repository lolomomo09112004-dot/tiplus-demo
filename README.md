# Tiplus, démonstration

L'appli d'un commerce de quartier : commande à l'avance, carte de fidélité, fournées, stories, assistant.
Site statique (aucune étape de construction) et deux fonctions serverless. Hébergement prévu : Vercel.

La boulangerie présentée est réelle, mais **cette démonstration n'est pas officielle** : elle n'a ni commandé, ni validé cette appli.
Les pages demandent donc aux moteurs de recherche de ne pas les indexer (`noindex`).

## Contenu

| Fichier | Rôle |
| --- | --- |
| `index.html` | L'appli entière |
| `sw.js`, `manifest.webmanifest`, `version.json` | Installation, hors connexion, annonce des mises à jour |
| `api/chat.js` | Malo, l'assistant (API Anthropic) |
| `api/contact.js` | Formulaire de contact et renonciation au contrat (Resend) |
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
7. **Notifications** : elles s'affichent quand l'appli est ouverte. Pour prévenir une appli fermée, il faut un serveur d'envoi (Web Push).
8. **Commandes, tampons et récompenses** : ils sont enregistrés sur le téléphone. Pour les recevoir en boutique, il faut une base de données.
   Le code de caisse change toutes les 30 secondes et ne compte qu'une fois par téléphone, mais il est calculé dans l'appli : un service en ligne devra le signer pour empêcher la fraude.
9. **Photos et produits de la Boutique** : ce que le commerçant change dans « Ma boutique » reste sur son téléphone. Pour que ses clients le voient, il faut un compte commerçant, une base de données et un espace de stockage d'images.
   Les photos d'exemple sont à remplacer par les siennes (voir `photos/CREDITS.md`).
10. Retirer `noindex` (dans `index.html` et `vercel.json`) quand l'appli porte le nom d'un vrai client.

## Réglages Vercel (Settings > Environment Variables)

| Variable | Pour |
| --- | --- |
| `ANTHROPIC_API_KEY` | Réponses de Malo aux questions libres |
| `RESEND_API_KEY`, `CONTACT_TO`, `CONTACT_FROM` | Réception des messages du formulaire |

Sans elles, l'appli fonctionne : Malo garde ses réponses locales, et le formulaire dit que le message n'est pas parti.

## Publier une nouvelle version

Changer le numéro dans `version.json` **et** la constante `C` de `sw.js`. Les téléphones qui ont l'appli ouverte proposent alors « Actualiser ».
