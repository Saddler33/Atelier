# Atelier

Prototype web responsive de mise en relation entre particuliers et artisans, version 0.2 (alpha).

**Application (déploiement Git) :** https://atelier-mu-three.vercel.app

**Ancienne démo conservée :** https://atelier-artisans-demo.vercel.app

## Démarrage local

Aucune dépendance de build pour cette version statique. Depuis la racine du dépôt, lancer `python3 -m http.server 8000`, puis ouvrir http://localhost:8000.

## Fonctionnalités

- Annuaire fictif avec recherche par métier et ville, géolocalisation et connexion en lecture à Supabase (annuaire local de secours).
- Réservation de créneaux, demande de devis, choix des pièces jointes, tableaux de bord et simulation des abonnements.
- Chantiers, factures fournisseurs saisies manuellement, catalogue achats, simulateur de marge et brouillons commerciaux.

## Structure

- `index.html` : interface
- `style.css` : styles responsive
- `app.js` : logique du prototype
- `supabase/migrations/` : schéma initial et politiques RLS (déjà appliqués au projet Atelier ; ne pas réexécuter sur cette base).

## Limites de l'alpha

Seul l'annuaire est connecté au service de données. Les réservations, devis et données artisan restent dans le navigateur. Les pièces jointes ne sont pas transférées. Authentification, synchronisation multi-utilisateurs, OCR, paiement réel, facturation réglementaire et tests navigateur restent à réaliser.

La clé Supabase intégrée est une clé publiable destinée au client web, pas une clé de service. Ne jamais committer de secrets, de clés privées, ni de données clients. Le projet Vercel `atelier` est relié au dépôt GitHub. Les commits sur `main` déclenchent un déploiement de production ; les autres branches servent aux prévisualisations. L'ancien projet `atelier-artisans-demo` reste indépendant.
