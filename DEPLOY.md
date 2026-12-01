# Mise en ligne — Cédric Raúl Films

Le site tourne sur le Raspberry Pi (`master01`). Tout se fait **depuis le Mac**, dans le dossier `website/`, avec une seule commande.

## Mettre le site en ligne

```bash
./mettre-en-ligne.sh
```

Le script :

1. vérifie que le serveur est joignable et que GitHub n'a rien de plus récent ;
2. affiche la liste des **médias** et du **code** qui vont partir, puis demande confirmation ;
3. envoie les vidéos et images de `public/media/` sur le serveur ;
4. enregistre le code dans git (il demande une phrase pour décrire les changements) et le pousse sur GitHub ;
5. construit la nouvelle version **à part** et la teste, pendant que le site actuel continue de tourner ;
6. active la nouvelle version (coupure de quelques secondes) et vérifie que https://cedricraulfilms.fr répond.

Si la construction ou le test échoue, le site en ligne ne change pas. Si la nouvelle version ne démarre pas, le script revient tout seul à l'ancienne.

Pour voir ce qui partirait, **sans rien envoyer** :

```bash
./mettre-en-ligne.sh --essai
```

## Revenir en arrière

Chaque mise en ligne garde la version précédente sur le serveur. Pour y revenir :

```bash
./mettre-en-ligne.sh --retour
```

## Ajouter un film

1. Déposer la vidéo (`.mp4`, H.264) et son affiche (`.jpg`, 1920×1080) dans `public/media/video/`.
2. Ajouter une entrée dans `src/data/films.ts` (l'ordre de la liste est l'ordre d'affichage, volontairement mélangé).
3. Vérifier en local : `npm run dev`, puis http://localhost:4321.
4. `./mettre-en-ligne.sh`

## Comment c'est organisé sur le serveur

| Quoi | Où (sur `master01`) |
|---|---|
| Dépôt git du site (branche `main`, poussée sur GitHub) | `/home/smleye/website_cedric_raul_films` |
| Versions construites, une par mise en ligne | `/home/smleye/cedricraulfilms-release-<commit>-<date>/` |
| Version active | le lien `dist` du dépôt pointe vers `…/cedricraulfilms-release-…/dist` |
| Vidéos et images servies (hors git, partagées par toutes les versions) | `/home/smleye/cedricraulfilms-media` |
| Service du site (Node, port 4321) | `cedric-raul` (`/etc/systemd/system/cedric-raul.service`) |
| Secrets SMTP du formulaire de contact | `/etc/cedric-raul/app.env` |
| Nginx (HTTPS, proxy vers le port 4321) | `/etc/nginx/sites-enabled/cedricraulfilms` |
| Journaux du site | `/var/log/cedric-raul/app.log` et `error.log` |

Ce qui va dans git : le code et les **affiches** (`.jpg`). Ce qui n'y va pas : les **vidéos** (`.mp4`, trop lourdes), envoyées à part dans le dossier des médias.

Le dossier local du Mac n'est pas un dépôt git : c'est le script qui compare ses fichiers avec ceux du serveur et n'envoie que ce qui a changé. Un fichier **supprimé** sur le Mac n'est pas supprimé sur le serveur : le faire à la main (`git rm` dans le dépôt du serveur), puis lancer la mise en ligne.

## En cas de problème

```bash
# Se connecter au serveur
ssh smleye@master01

# État du site et derniers messages
sudo systemctl status cedric-raul
tail -n 50 /var/log/cedric-raul/error.log

# Redémarrer le site
sudo systemctl restart cedric-raul

# Vérifier les pages principales
cd /home/smleye/website_cedric_raul_films && ./healthcheck.sh
```

Messages courants du script :

- **« Impossible de joindre le serveur »** : le Raspberry Pi est éteint ou hors réseau.
- **« GitHub contient des modifications absentes du serveur »** : quelqu'un a poussé sur GitHub sans passer par le serveur. Les récupérer : `ssh smleye@master01 'cd /home/smleye/website_cedric_raul_films && git pull --ff-only'`, et reporter ces changements dans le dossier du Mac avant de relancer.
- **« Le dépôt du serveur contient des modifications non enregistrées »** : un fichier a été modifié directement sur le serveur. Regarder avec `git status` dans le dépôt du serveur, puis l'enregistrer ou l'annuler.
- **« La construction a échoué »** : le chemin du fichier `construction.log` est indiqué. Le site en ligne n'a pas changé.

## Changer les dépendances

Si `package.json` change (ajout ou mise à jour d'un paquet npm), le script s'arrête : c'est à faire à la main, car les dépendances sont partagées avec la version en ligne.

```bash
# Envoyer package.json et package-lock.json sur le serveur
rsync package.json package-lock.json smleye@master01:/home/smleye/website_cedric_raul_films/
ssh smleye@master01 'cd /home/smleye/website_cedric_raul_films && npm install && git add package.json package-lock.json && git commit -m "Met à jour les dépendances" && git push'
# Puis mettre en ligne normalement
./mettre-en-ligne.sh
```

## Faire le ménage

Les anciennes versions restent sur le serveur (environ 7 Mo chacune, sans les vidéos). Pour supprimer celles de plus de 60 jours, sauf la version active :

```bash
ssh smleye@master01 'ACTIVE=$(readlink /home/smleye/website_cedric_raul_films/dist | sed "s#/dist##"); find /home/smleye -maxdepth 1 -name "cedricraulfilms-release-*" -mtime +60 ! -path "$ACTIVE" ! -name "*ebf6dbe*" -print'
```

La commande ci-dessus **liste** seulement. Remplacer `-print` par `-exec rm -rf {} +` pour supprimer. Ne jamais supprimer `cedricraulfilms-release-ebf6dbe.3Jchvw` : il contient le dossier des médias.

## Réinstaller le serveur de zéro

Uniquement si le Raspberry Pi est remplacé. Prérequis : Node.js 20, nginx, certbot, git, une clé SSH autorisée sur GitHub.

```bash
git clone git@github.com:cedricSMLA/website_cedric_raul_films.git /home/smleye/website_cedric_raul_films
cd /home/smleye/website_cedric_raul_films
npm install
sudo ./deploy.sh        # service systemd, secrets SMTP, nginx
sudo certbot --nginx -d cedricraulfilms.fr -d www.cedricraulfilms.fr
mkdir -p /home/smleye/cedricraulfilms-media/video /home/smleye/cedricraulfilms-media/photo
```

Puis, depuis le Mac : `./mettre-en-ligne.sh`. Il envoie les vidéos et construit la première version. Penser aussi à rediriger les ports 80 et 443 de la box vers le Raspberry Pi.
