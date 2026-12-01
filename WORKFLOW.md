# Travailler sur le site au quotidien

Trois étapes, toutes depuis le Mac, dans le dossier `website/` :

```
Modifier  →  Vérifier en local  →  Mettre en ligne
```

## 1. Modifier

Les fichiers qu'on touche le plus souvent :

| Pour changer… | Fichier |
|---|---|
| Les films de la page d'accueil (ordre, noms, dates) | `src/data/films.ts` |
| Les vidéos et leurs affiches | `public/media/video/` |
| Les forfaits et tarifs | `src/data/forfaits.ts` |
| Les liens et infos générales (Instagram, YouTube, localisation) | `src/data/site.ts` |
| Le texte d'une page | `src/pages/<page>.astro` |

## 2. Vérifier en local

```bash
npm run dev
```

Le site s'ouvre sur http://localhost:4321 et se met à jour à chaque modification. Il est aussi visible depuis un téléphone sur le même Wi-Fi, à l'adresse `http://<adresse-du-Mac>:4321`.

Rien de ce qu'on fait en local n'est visible en ligne.

## 3. Mettre en ligne

```bash
./mettre-en-ligne.sh
```

Le script montre ce qui va partir, demande confirmation, enregistre les changements sur GitHub et met la nouvelle version en ligne. En cas de souci : `./mettre-en-ligne.sh --retour`.

Tous les détails sont dans [DEPLOY.md](DEPLOY.md).

## Bon à savoir

- **Le dossier du Mac n'est pas un dépôt git.** L'historique des versions est sur le serveur et sur GitHub, et c'est le script qui s'en occupe. Il ne faut pas modifier les fichiers directement sur le serveur : le script s'arrête s'il y trouve des changements non enregistrés.
- **Les vidéos ne vont pas sur GitHub**, seulement sur le serveur : elles sont trop lourdes. Garder les originaux ailleurs (ex. `/Volumes/Archives/TEASER`).
- **Les secrets** (mot de passe SMTP du formulaire de contact) ne sont jamais dans le code : en local dans `.env`, sur le serveur dans `/etc/cedric-raul/app.env`.
