# Le serveur de Tiplus

Une base Supabase (Paris), sans autre service : comptes commerçants, boutiques, photos, commandes, fidélité, notifications.

| Fichier | Rôle |
| --- | --- |
| `001_tiplus.sql` | Les tables et toutes les règles : prix, horaires, stocks, droits, durées de conservation |
| `002_photos.sql` | Le dossier des photos : lecture publique, dépôt seulement sous un nom réservé par la base |
| `tiplus/index.ts` | Les notifications et le ménage des photos retirées |

## Comment c'est protégé

- Les tables sont dans un schéma privé. L'appli ne passe que par une fonction, `public.tiplus`, qui vérifie tout.
- Le mot de passe ne quitte pas le téléphone : seule une empreinte part, et elle est chiffrée une seconde fois dans la base.
- Le prénom et le téléphone d'un client sont effacés 30 jours après le retrait.
- Les notifications sont chiffrées pour chaque téléphone et ne partent que vers Apple, Google, Mozilla et Microsoft.

## Installer

1. Créer un projet Supabase dans la région `eu-west-3` (Paris) et activer l'extension `pg_net`.
2. Exécuter `001_tiplus.sql`, puis `002_photos.sql`.
3. Déployer `tiplus/index.ts` sous le nom `tiplus`, sans vérification de jeton (`verify_jwt` désactivé) : la fonction contrôle elle-même ce qu'elle reçoit.
4. Indiquer à la base l'adresse de la fonction et celle du site :
   `insert into tiplus.reglages values ('fonction', 'https://<projet>.supabase.co/functions/v1/tiplus'), ('sujet', 'https://tiplus-demo.vercel.app');`
5. Appeler la fonction une fois : elle crée ses clés de notification.
6. Créer la première invitation : `insert into tiplus.invitations (h, fondateur) values (tiplus.empreinte('VOTRECODE'), true);`
7. Mettre l'adresse du projet et sa clé publique dans l'appli.
