# FCS Pack Manager V4

Application web statique destinée à être publiée avec GitHub Pages.

## Publication
1. Déposer `index.html` à la racine du dépôt `adjassin/fcs-pack-manager`.
2. Dans GitHub : Settings → Pages.
3. Choisir `Deploy from a branch`, branche `main`, dossier `/ (root)`, puis Save.
4. Attendre la fin du déploiement et récupérer l'URL HTTPS fournie par GitHub Pages.
5. Dans Supabase → Authentication → URL Configuration : définir cette URL comme Site URL et l'ajouter aux Redirect URLs (avec `/**` si nécessaire).

## Sécurité
Le fichier utilise l'URL du projet Supabase et une clé publishable côté navigateur. Ne jamais ajouter une clé `service_role` ou une clé secrète dans ce dépôt. Les données doivent rester protégées par les politiques RLS Supabase.
