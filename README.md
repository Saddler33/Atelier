# Atelier — Alpha 0.16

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

## Dossiers de chantier — v0.5

Depuis Mon historique > Chantiers > Ouvrir le dossier, l’artisan peut rattacher les références de devis, factures clients et fournisseurs, déposer des PDF ou photos (20 Mo maximum) selon sa formule, saisir ses fournitures, heures et autres frais directs, et consulter les indicateurs calculés en SQL. Le particulier ne voit que les documents commerciaux explicitement partagés. Toutes les données financières internes sont protégées par RLS ; l’administration ne bénéficie pas d’un accès automatique à ces données.

Les montants des factures émises ou payées déterminent le CA facturé ; les factures marquées payées déterminent les encaissements déclarés. Les devis et brouillons ne sont pas du CA. Les coûts directs sont les factures fournisseurs enregistrées ou payées, les fournitures non déjà comprises dans ces factures, la main-d’œuvre et les autres frais. Marge directe = CA facturé HT moins coûts directs, hors frais généraux, impôts et cotisations non saisis. Les factures multi-chantiers doivent être ventilées manuellement : aucun contrôle global des doubles affectations. Aucun rapprochement bancaire, paiement partiel, avoir ou génération de facture réglementaire ; import de documents existants et saisie manuelle, pas d’OCR.

Toutes les formules peuvent suivre les coûts et les montants facturés. Premium permet le stockage et le partage des documents commerciaux ; les factures fournisseurs peuvent être importées par tous. Un fichier transféré ne peut pas être remplacé ; le transfert peut être réessayé en cas d’échec. Retirer le partage révoque l’accès futur, pas les copies déjà téléchargées.

La migration 202612160004_atelier_v05_job_folders.sql est déjà appliquée. Les tests SQL avec données temporaires ont vérifié les totaux et permissions, mais l’import réel de fichiers et le parcours multi-utilisateurs sur navigateur restent à tester.

## Envoi de devis et factures par e-mail — v0.6

Depuis un dossier, Premium peut préparer un e-mail pour un devis non annulé ou une facture client émise/payée disposant d'un fichier. Le nom du client et les références sont insérés dans le modèle ; l'adresse de destination est saisie et mémorisable par chantier. Deux modèles réutilisables (devis et facture) sont stockés sous RLS. Variables : {client}, {artisan}, {reference}, {chantier}, {montant}, {date}, {type}. Les factures fournisseurs ne sont jamais proposées pour cette fonction.

Modes disponibles : téléchargement d'un fichier MIME .eml (destinataire, objet, texte et fichier original ; ouverture en brouillon selon la messagerie), partage natif du fichier et du texte si le navigateur le supporte (destinataire à renseigner dans la messagerie), ou mailto avec téléchargement du document à joindre manuellement. Aucun envoi automatique ni statut de délivrance. Les brouillons .eml contiennent des données personnelles et doivent être protégés comme les documents d'origine.

### Option Gmail directe (code présent, non activé)

Dans Google Cloud / Google Auth Platform, activer Gmail API, créer un client OAuth Web, déclarer l'origine JavaScript autorisée https://atelier-mu-three.vercel.app, configurer l'écran de consentement et les comptes de test, puis renseigner uniquement l'identifiant OAuth public dans mail-config.js. Ne jamais placer un secret OAuth ou un jeton dans le dépôt. La portée gmail.compose permet de créer des brouillons dans la boîte du compte Google explicitement autorisé ; respecter la procédure Google de vérification des scopes avant une diffusion publique. L'utilisateur doit encore ouvrir Gmail et envoyer le brouillon lui-même. Les jetons restent en mémoire, ne sont pas stockés dans Supabase et ne sont pas réutilisés. Outlook/IMAP/SMTP ne sont pas connectés par OAuth dans cette version.

Docs Google : https://developers.google.com/workspace/gmail/api/guides/drafts et https://developers.google.com/workspace/gmail/api/quickstart/js.

La migration 202612160005_atelier_v06_document_mail.sql est déjà appliquée. Les tests SQL et MIME sont réussis ; le comportement réel des logiciels de messagerie, le partage mobile et le parcours Gmail OAuth doivent être validés en navigateur.

## Notifications — v0.7

Disponibles pour les particuliers et artisans, sans restriction d'abonnement. La cloche affiche les notifications persistantes non lues. Les événements sont créés par la base lors d'une réservation, d'une nouvelle demande, d'un changement d'état, d'une création/modification de chantier, d'un partage/modification de document commercial ou d'une modification administrative du profil professionnel. Les messages ne contiennent ni coordonnées privées, ni prix, ni pièces jointes. Le centre permet de marquer les messages comme lus et de retrouver son historique.

Push Web : installer Atelier sur l'écran d'accueil sur iOS/iPadOS 16.4 ou ultérieur, puis ouvrir Notifications et autoriser les alertes ; sur Android, utiliser un navigateur compatible. Le consentement est individuel par appareil. Un bouton de test est disponible après activation ; la déconnexion désabonne l'appareil. Les notifications internes restent disponibles sans autorisation push. Les réglages du système, la connexion et les navigateurs peuvent retarder ou bloquer la livraison.

Infrastructure : manifest, service worker, RLS sur les notifications et abonnements push, file privée de livraison, Edge Function atelier-push-worker (npm:web-push@3.6.7), clés VAPID stockées via Vault, appels pg_net avec défis à usage unique et tâche cron de réessai chaque minute. Les abonnements expirés sont supprimés. Les messages utilisent un identifiant de notification pour limiter les doublons. Ne pas exposer les clés privées ou jetons de travail. Les migrations v0.7 et v0.7 disposable challenge sont déjà appliquées sur Atelier.

Les tests SQL de routage, cloisonnement, lecture et mise en file sont réussis. Une réception réelle sur téléphone doit être validée par l'utilisateur avec le bouton de test ; aucune souscription physique n'a été créée pour cette recette.

## Moyens de paiement — v0.8

Tous les artisans peuvent sélectionner plusieurs moyens de paiement acceptés dans leur profil : espèces, chèque, carte bancaire et virement bancaire. Les fiches publiques des profils validés et publiés affichent uniquement les méthodes déclarées, avec un pictogramme et un libellé. Une sélection vide est affichée comme « Non renseignés ». Aucun paiement n’est encaissé par Atelier et aucune donnée bancaire n’est collectée par cette fonction. La migration 202612160008_atelier_payment_methods.sql est déjà appliquée. Les tests de sauvegarde, de visibilité et de droits d’accès ont réussi en SQL.

## Interface mobile — v0.9

Nouvel accueil responsive, identité vert profond / sauge / crème / doré, photographie issue de la maquette validée, navigation fixe et accessible (Accueil, Rendez-vous, Chantiers, Profil, Recherche). L'accueil présente les prochains rendez-vous et les compteurs d'activité réels, adaptés au rôle. Le prénom peut être renseigné dans Mon espace ; il est stocké comme métadonnée de personnalisation, jamais utilisé pour l'autorisation. Les fonctionnalités existantes et la démonstration financière sont conservées. Pas de messagerie ni de rappels préventifs fictifs. Tests de rendu JavaScript simulés sur trois états : visiteur, particulier, artisan ; recette visuelle réelle sur appareil à effectuer.

## Harmonisation des écrans — v0.10

Recherche : filtres métier/ville, raccourcis métiers, bascule liste/carte et accès à une fiche professionnelle détaillée avec coordonnées et paiements déclarés. Agenda : navigation hebdomadaire, sélection d’une journée, choix des dates et créneaux dans le formulaire de réservation ; heures de Paris. Dossiers : onglets Vue d’ensemble, Devis & factures, Achats & temps, avec séparation des informations privées inchangée.

Le dashboard financier est connecté aux dossiers et accessible depuis l’accueil et le profil artisan. Classique conserve le suivi par chantier ; Essentiel affiche le CA facturé sur douze mois calendaires glissants (mois en cours et onze mois précédents) ; Premium ajoute jour, semaine, mois et depuis inscription, encaissements déclarés, coûts directs, marge et montants à encaisser. Les données sont lues via les politiques RLS existantes. Les totaux utilisent les dates des factures et coûts, pas les dates de paiement ; les devis, brouillons et dépenses déjà incluses dans les factures fournisseurs sont exclus conformément au modèle. Ce n’est pas une comptabilité exhaustive. Trafic, abonnements payés et coût d’acquisition ne sont pas encore mesurés. Aucun changement de schéma ni de droits RLS.

Tests JavaScript : syntaxe, calculs sur données de test, bornes de périodes et heure d’été/hiver. La recette visuelle complète dans un navigateur et les parcours réels multi-utilisateurs restent à réaliser.

## Avis clients et modération — v0.11

Les avis sont accessibles aux particuliers connectés pour tous les profils validés/publiés, indépendamment de la formule. Expérience réelle déclarée, date et commentaire requis, une contribution par compte et artisan. Aucune affirmation de vérification systématique des expériences. Note sur cinq clés à molette ; affichage de la moyenne et du nombre d'avis publics.

Tous les avis suivent le même délai de 48 heures ; les notes de 1 et 2 déclenchent une notification prioritaire à l'administration. L'administration peut contacter les deux parties (adresses privées via RPC réservée aux administrateurs), consigner une note, marquer un avis examiné et motiver un refus objectif. Elle ne modifie ni le texte ni la note. Les critiques légitimes sont publiées, même sans décision manuelle, à l'issue du délai commun (cron chaque minute). Un refus notifie l'auteur, qui peut consulter le motif. Signalement gratuit après connexion, sans retrait automatique. Les auteurs peuvent retirer leur propre avis. Visibilité publique limitée à trois ans, sans identifiant public de l'auteur ; durée de conservation des données internes et politique RGPD à finaliser avant commercialisation. Le contrôle n'est pas une analyse automatique du sentiment ni une vérification d'authenticité systématique.

La migration 202612160009_atelier_reviews_moderation.sql est appliquée. Les tests transactionnels valident les trois formules, l'isolation des avis et coordonnées, le délai de publication commun, les notifications prioritaires, la moyenne incluant les avis négatifs, le refus motivé et le retrait. La réception push réelle et les parcours navigateur restent à vérifier.

## Signalements de comportements — v0.12

Indépendants des avis publics et accessibles aux trois formules. Bouton Signaler depuis l'espace utilisateur, une fiche publique, les demandes, rendez-vous et dossiers de chantier. Sélection du profil opposé, catégorie (12 choix dont Autre), description de 20 à 4000 caractères, chantier commun facultatif. Un artisan ne peut signaler que ses contacts Atelier (demande, rendez-vous ou chantier). Un particulier peut signaler un artisan publié/validé ou un ancien contact. La base vérifie les identités et l'association du chantier. Pas d'annuaire public des particuliers. Maximum cinq dépôts par 24 h et détection de doublons identiques.

Le signalement n'est jamais publié et n'est pas accessible au profil signalé par l'API. Seuls son auteur et les administrateurs autorisés le consultent. Les administrateurs reçoivent une notification, accèdent aux coordonnées privées et au contexte du chantier, enregistrent le suivi et le statut ; les notes internes sont protégées séparément. L'auteur reçoit une notification de changement de statut. Aucun signalement ne déclenche de sanction automatique. Une prise de contact peut nécessiter de révéler certains faits : ne pas promettre l'anonymat absolu. Pas de pièces justificatives jointes dans cette version, ni service d'urgence. Politique de conservation, droit de réponse et procédure contradictoire à formaliser avant commercialisation.

La migration 202612160010_atelier_conduct_reports.sql est appliquée. Tests SQL transactionnels réussis : deux rôles, formule Classique, chantier facultatif, refus des profils/liaisons non autorisés, confidentialité, droits administrateurs, historique et notifications. Recette navigateur et réception push réelle à effectuer.

## Accompagnement et règlements hors plateforme — v0.13

Atelier ne collecte pas les paiements des chantiers, ne réalise pas de transaction bancaire et ne prélève pas de commission sur les travaux. L'abonnement reste le modèle économique (paiement des abonnements non connecté). Tous les artisans disposent d'un onglet Règlements par chantier : montant convenu TTC facultatif, règlements reçus (espèces, chèque, carte, virement), date et référence, solde calculé. Corrections motivées conservées avec horodatage, montants d'origine non modifiables et non supprimables. Pas de gestion des remboursements/avoirs. Avertissement de prudence sur le cumul des espèces au-delà de 1 000 EUR, et sur la dette totale connue dans l'interface : exceptions légales possibles, enregistrer fidèlement le règlement ne rend pas un paiement non conforme licite. Voir https://www.service-public.gouv.fr/particuliers/vosdroits/F10999.

Les modes de facturation sont : pièce existante importée/référencée, gestion externe, ou facturation à venir ; le mode est demandé à la clôture dans l'interface. La création réglementaire de factures n'est pas encore implémentée. L'import de pièces reste soumis aux droits existants. Charte professionnelle versionnée (2026-12-v1), horodatée à l'acceptation ; requise lors de la création ou modification du profil artisan, y compris les profils existants lors de leur prochaine modification. Charte à faire valider juridiquement avant lancement. Nouvelle catégorie confidentielle : suspicion de travail dissimulé ou refus de justificatif obligatoire ; pas de sanction automatique.

Le dashboard Premium affiche les règlements saisis TTC à leur date de réception et par moyen de paiement, séparés du CA facturé HT et des statuts de facture historiques. Aucun double comptage entre ces deux séries. L'export CSV privé (toutes formules) contient les données de chantier, factures, achats/temps, règlements et corrections, paramètres de facturation ; protection des cellules texte contre l'injection de formules. Export de gestion, pas un FEC réglementaire, ni un fichier DAC7. Pas de rapprochement bancaire, de migration fictive des anciens paiements, ni de déclaration fiscale automatique.

**Avant commercialisation :** faire valider l'assujettissement DPI-DAC7 et les obligations d'information, de collecte, de conservation, de vérification et de déclaration de l'opérateur. L'absence d'encaissement par Atelier ne suffit pas à exclure DAC7, notamment si les contreparties sont connues ou raisonnablement connaissables. Voir BOFiP BOI-INT-AEA-30-10 et https://www.impots.gouv.fr/transfert-dinformations-en-application-des-dispositifs-dpi-dac7-plateformes-deconomie-collaborative. Prévoir le dispositif déclaratif si applicable ; la charte ne remplace ni les CGU/CGV ni cette analyse.

Migration 202612160011_atelier_offplatform_receipts.sql appliquée. Tests SQL transactionnels réussis : charte, seuil espèces, corrections, droits d'accès, facturation externe, catégorie de signalement. Tests JavaScript des totaux et de l'échappement CSV réussis. Parcours réel navigateur et export dans Excel à vérifier.

## Configuration avant la recette

Dans Supabase > Authentication > URL Configuration, définir Site URL sur https://atelier-mu-three.vercel.app et autoriser https://atelier-mu-three.vercel.app/ comme redirect URL. Vérifier la confirmation e-mail, la politique de mot de passe côté serveur et la délivrabilité SMTP. Aucun compte administrateur n’est attribué automatiquement.

Pour attribuer l’administration, le propriétaire doit d’abord créer son propre compte et confirmer son adresse. Un opérateur autorisé contrôle son UUID dans Authentication > Users, puis insère cet UUID vérifié dans `public.atelier_admins` depuis le SQL Editor. Les utilisateurs ne peuvent pas s’attribuer ce privilège.

## Données et déploiement

Les migrations dans `supabase/migrations/` sont déjà appliquées au projet Atelier. Ne pas les rejouer sur cette base. Le dépôt GitHub est relié au projet Vercel `atelier`, branche `main`. Les commits déclenchent un déploiement. La clé Supabase intégrée est publiable, jamais une clé de service.

## Limites de l’alpha

Les fonctions financières historiques sont conservées dans /demo.html, sans lien avec les comptes réels. Pas de paiement, de vérification automatique SIRET, d’annulation/replanification de RDV, de modération antivirus, d’OCR, de facturation légale ou de notifications transactionnelles dédiées. Le quota de cinq fichiers est contrôlé par le formulaire, pas par un quota serveur. L’adresse de confirmation et les parcours multi-utilisateurs doivent être testés dans un navigateur. Aucun document réel sensible avant validation complète et conformité RGPD.

## Navigation et identifiants — v0.15

Accès au compte par une icône en haut à droite sur tous les écrans, suppression du tab Profil en bas (quatre onglets conservés). Rubrique Identité et Connexion, e-mail issu de Supabase Auth et statut réel de confirmation, mot de passe toujours masqué. Modification e-mail et mot de passe via Auth, avec vérification applicative du mot de passe actuel dans un client temporaire sans persistance, puis fermeture de sa session locale. Confirmation du nouveau mot de passe, minimum 12 caractères, support du nonce de réauthentification si exigé par Auth. Les confirmations e-mail et règles de sécurité serveur dépendent des paramètres Supabase ; vérifier Secure email change, réauthentification, notifications de sécurité, SMTP, URL autorisées et protection des mots de passe compromis avant commercialisation. Le contrôle applicatif du mot de passe actuel ne remplace pas une politique serveur. Aucun ajout Mes proches. Démo artisan harmonisée sans collecte d’identifiants. Tests de syntaxe et vérification simulée du mot de passe actuel, de l’identité et du niveau MFA réussis ; parcours Auth réel à tester sur un compte de test.

## Projets multi-artisans — v0.16

Le particulier peut créer un projet privé avec plusieurs lots, renseigner ses besoins, une adresse privée facultative, la surface, le budget TTC, les dates et l'avancement déclarés. Recherche par métier, ville et département, avec extension géographique facultative. Les placements sponsorisés sont identifiés. Le particulier sélectionne explicitement les destinataires de ses demandes : jusqu'à 15 demandes Essentiel/Premium envoyées dans une seule transaction, avec description par lot. Les Classique restent accessibles par contact et réservation. Les photos et vidéos choisies sont copiées vers les demandes sélectionnées, les fichiers privés (dont PDF) ne sont pas transmis automatiquement. Les transferts de fichiers sont séparés de la transaction et les échecs sont signalés.

Les liens entre lots et demandes permettent de retrouver les chantiers créés à partir des demandes, ainsi que les dossiers existants rattachés par le particulier. RLS et MFA protègent les données du projet ; les artisans n'ont pas accès aux budgets, descriptions privées, documents ni aux autres lots. Les engagements et règlements TTC du projet sont saisis manuellement par le particulier, séparément des montants HT et règlements privés de l'artisan. Planning Gantt prévisionnel, dépendances déclarées (cycles interdits), alertes de dépassement du budget et d'incompatibilité de dates. Les rendez-vous ne sont jamais déplacés automatiquement. Aucune prescription technique ou validation de l'ordre des travaux.

Discussion facultative : le particulier crée un salon, invite les artisans dont un chantier est rattaché et non annulé. Ils acceptent ou déclinent ; l'accès peut être retiré, le salon désactivé. L'accès aux messages nécessite une adhésion acceptée et un chantier lié. Les participants acceptés peuvent lire les messages précédents ; aucun accès aux finances ou aux fichiers privés via le salon. Les notifications ne contiennent pas le texte des messages.

Atelier ne fournit ni maîtrise d'œuvre, ni mission de conception, de direction, de coordination technique ou de réception des travaux. Le particulier choisit et contracte directement avec les professionnels ; il leur fait confirmer dates, dépendances et contraintes et recourt à des intervenants qualifiés pour les missions et obligations de sécurité applicables. Les avertissements ne suffisent pas à eux seuls : valider le périmètre contractuel et la pratique opérationnelle avant commercialisation, notamment les articles 1792 et suivants du Code civil. Aucun encaissement des travaux ni commission.

Migrations 202612170001 à 202612170003 appliquées. Tests transactionnels réussis : création, deux lots, envoi groupé, restrictions d'abonnement, isolation, cycles, invitation et consentement, retrait d'accès. Tests de syntaxe et vérification HTTP de la version déployée réussis. Les alertes additionnelles, fichiers, notifications physiques, parcours navigateur et recette multi-utilisateur réelle restent à vérifier. Pas de calcul automatique à partir de devis HT, pas de réordonnancement technique automatique, pas de messagerie générale hors projet.
