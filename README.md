# Atelier — Alpha 0.4

**Application connectée :** https://atelier-mu-three.vercel.app

**Démonstration financière :** https://atelier-mu-three.vercel.app/demo.html

## Démarrage

Application web statique responsive. Lancer `python3 -m http.server 8000` depuis la racine pour la prévisualisation locale. Les dépendances navigateur sont Supabase JS 2.49.4 et Leaflet 1.9.4 (CDN épinglés).

## Parcours connecté

- Supabase Auth : inscription, connexion, récupération du mot de passe.
- Choix définitif du rôle particulier/artisan après authentification.
- Profils réels avec SIRET déclaré, zone approximative, publication après validation manuelle.
- Carte Leaflet / OpenStreetMap ; géolocalisation sur consentement.
- Créneaux d’une heure, réservation atomique et agenda partagé. Realtime sur les trois tables d’activité ; actualisation manuelle en secours.
- Demandes de devis Essentiel/Premium, stockage privé des photos et vidéos (5 par formulaire, 50 Mo par fichier au niveau du bucket), accès limité aux deux parties.
- Administration : statistiques agrégées, validation, suspension et attribution manuelle des offres de test.

## Historique partagé

Dans Mon espace > Mon historique, les particuliers et artisans retrouvent leurs demandes, rendez-vous et chantiers. Les filtres séparent les éléments en cours des éléments clôturés ou passés, avec pagination. L’artisan peut créer un chantier depuis un rendez-vous ou une demande acceptée, définir une date et modifier son état. Le particulier peut consulter son chantier, mais ne peut pas modifier son statut. Les références sources sont uniques ; les noms historiques restent disponibles même si un profil est dépublié. Les changements de chantier sont diffusés via Supabase Realtime.

La migration 202612160003_atelier_v04_history.sql est déjà appliquée. Les statuts et dernières dates sont conservés ; ce module n’est pas encore un journal d’audit de chaque changement ni une gestion financière.

## Configuration avant la recette

Dans Supabase > Authentication > URL Configuration, définir Site URL sur https://atelier-mu-three.vercel.app et autoriser https://atelier-mu-three.vercel.app/ comme redirect URL. Vérifier la confirmation e-mail, la politique de mot de passe côté serveur et la délivrabilité SMTP. Aucun compte administrateur n’est attribué automatiquement.

Pour attribuer l’administration, le propriétaire doit d’abord créer son propre compte et confirmer son adresse. Un opérateur autorisé contrôle son UUID dans Authentication > Users, puis insère cet UUID vérifié dans `public.atelier_admins` depuis le SQL Editor. Les utilisateurs ne peuvent pas s’attribuer ce privilège.

## Données et déploiement

Les migrations dans `supabase/migrations/` sont déjà appliquées au projet Atelier. Ne pas les rejouer sur cette base. Le dépôt GitHub est relié au projet Vercel `atelier`, branche `main`. Les commits déclenchent un déploiement. La clé Supabase intégrée est publiable, jamais une clé de service.

## Limites de l’alpha

Les fonctions financières historiques sont conservées dans /demo.html, sans lien avec les comptes réels. Pas de paiement, de vérification automatique SIRET, d’annulation/replanification de RDV, de modération antivirus, d’OCR, de facturation légale ou de notifications transactionnelles dédiées. Le quota de cinq fichiers est contrôlé par le formulaire, pas par un quota serveur. L’adresse de confirmation et les parcours multi-utilisateurs doivent être testés dans un navigateur. Aucun document réel sensible avant validation complète et conformité RGPD.
