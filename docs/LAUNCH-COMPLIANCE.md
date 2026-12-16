# Atelier — conditions préalables au lancement commercial (16 décembre 2026)

Ce document est un plan de mise en conformité, pas un certificat de conformité. La version alpha reste destinée aux tests sans documents sensibles.

## Éditeur et contrats
- [ ] Identifier l'exploitant : dénomination, forme, siège, SIREN/SIRET/RCS, TVA si applicable, directeur de publication, contact professionnel, hébergeur et coordonnées exactes.
- [ ] Rédiger CGU particuliers/artisans, CGV des abonnements, tarifs HT/TTC, durée, reconduction, résiliation, modalités de remboursement ; déterminer les règles de rétractation applicables.
- [ ] Formaliser responsabilité de l'intermédiation, absence d'encaissement des travaux, contrats conclus entre parties, responsabilité des artisans. Ne pas exclure abusivement les obligations propres à Atelier.
- [ ] Valider le médiateur de la consommation compétent si applicable et procédure de réclamation ; ne pas assimiler l'assistance Atelier à un médiateur agréé.
- [ ] Mettre en place acceptation versionnée des CGU/CGV et preuve de souscription/résiliation avant facturation réelle.

## Plateforme
- [ ] Transparence du référencement : paramètres de classement réellement utilisés, influence de l'abonnement et identification de la mise en avant payante, déréférencement et suspension.
- [ ] Vérification des professionnels : identité, SIRET, qualifications et assurances pertinentes ; vérifier le statut professionnel et la couverture réelle, distinguer identité vérifiée d'une certification de qualité.
- [ ] Avis : règles publiques, authenticité déclarée, traitement non discriminatoire, publication et refus motivés.
- [ ] Examiner le champ du DSA et du règlement P2B ; procédure de notification de contenus illicites accessible même aux non-inscrits si requise, décisions motivées, recours, contacts autorités et utilisateurs, obligations de transparence selon taille et qualification. Les signalements internes actuels ne suffisent pas à eux seuls.
- [ ] Analyse DPI-DAC7 avec fiscaliste ; si applicable, collecte et vérification des informations obligatoires et déclaration sécurisée, information des prestataires. Aucun encaissement ne garantit une exemption.

## RGPD
- [ ] Identifier le responsable de traitement, les finalités et bases légales, les destinataires, les éventuels transferts et garanties ; qualifier les rôles Atelier/artisans.
- [ ] Tenir registre des traitements, contrats sous-traitants, analyser les risques et nécessité d'AIPD.
- [ ] Valider les durées et automatiser purge/archivage des tables, pièces jointes, sauvegardes et journaux ; pas de conservation indéfinie.
- [ ] Vérifier les demandes d'accès/portabilité/rectification/opposition/limitation/effacement, remettre les données de façon sécurisée, répondre normalement sous un mois ; mettre en place fermeture réelle, révocation des sessions, effacement ou anonymisation et exceptions légales documentées.
- [ ] Informations complètes et accessibles avant collecte ; contact dédié y compris sans compte, procédure CNIL. Marketing séparé et facultatif ; aucun marketing activé actuellement. Inventorier cookies, stockage, cartes et SDK ; demander consentement préalable pour les traceurs non nécessaires si ajoutés.
- [ ] Politique de violation de données, notification CNIL sous 72 h lorsque requise, gestion des sous-traitants et incidents.

## Sécurité et exploitation
- [ ] Tester réellement le MFA TOTP (activation, déconnexion/reconnexion, retrait, récupération sécurisée), imposer MFA aux administrateurs avant production. Les politiques RLS et RPC existent et ont été testées en SQL avec AAL simulé.
- [ ] Activer protection des mots de passe compromis (avertissement Supabase persistant), SMTP transactionnel et récupération de compte.
- [ ] Audit indépendant des autorisations, stockage, liens signés, logs, sauvegardes, restauration, sécurité du front-end, dépendances, limites d'usage et exposition publique.
- [ ] Ne pas présenter les fichiers privés comme chiffrés de bout en bout ; vérifier chiffrement au repos et garanties contractuelles.
- [ ] Valider règles des factures et obligations de facturation électronique si édition implémentée ; export actuel non FEC, pas de paiement des travaux.
- [ ] Recette mobile et multi-utilisateur, accessibilité et obligations applicables, support et procédures opérationnelles.
- [ ] Passer de l'alpha à la commercialisation seulement après validation juridique/fiscale et technique.

## Sources officielles
- https://entreprendre.service-public.gouv.fr/vosdroits/F37351
- https://entreprendre.service-public.gouv.fr/vosdroits/F33338
- https://www.cnil.fr/fr/preparer-lexercice-des-droits-des-personnes
- https://www.cnil.fr/fr/comprendre-mes-droits/le-droit-leffacement-supprimer-vos-donnees-en-ligne
- https://www.cnil.fr/fr/passer-laction/les-durees-de-conservation-des-donnees
- https://www.economie.gouv.fr/dgccrf/laction-de-la-dgccrf/les-enquetes/plateformes-de-travaux-domicile-des-pratiques-commerciales
- https://www.arcom.fr/espace-professionnel/reglement-sur-les-services-numeriques-ou-dsa-obligations-et-services-concernes
- https://www.impots.gouv.fr/transfert-dinformations-en-application-des-dispositifs-dpi-dac7-plateformes-deconomie-collaborative
