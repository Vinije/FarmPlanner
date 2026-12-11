# Releasing Farm & Travel Advisor

## One-time setup

1. **Create the CurseForge project** at <https://authors.curseforge.com/> (game: World of Warcraft, category e.g. *Map & Minimap*). Pick the GPL-3.0 licence, add the description from the README and the screenshots. A new project is moderated before it goes public.
2. **Put the project id in the toc.** The id is shown on the project page ("Project ID"). Add this line to `FarmPlanner.toc`:
   ```
   ## X-Curse-Project-ID: 123456
   ```
3. **Create an API token** at <https://wow.curseforge.com/account/api-tokens> and save it in the GitHub repository as the secret `CF_API_KEY` (Settings, Secrets and variables, Actions).
4. **Check the game version.** The packager takes it from `## Interface:` in the toc. If CurseForge does not list the Forever client version for that number, upload the first file by hand once, or pass the right game version with `args: -g <version>` in `.github/workflows/release.yml`.

## Releasing a version

```
git tag v0.2.0
git push origin v0.2.0
```

The workflow (`.github/workflows/release.yml`) builds the zip with the BigWigs packager, fills in `@project-version@` in the toc, writes a changelog from the commit messages and uploads it to CurseForge and to GitHub Releases. CurseForge, WowUp and Wago clients then offer the update to every user.

Use a `-alpha` or `-beta` suffix on the tag (`v0.3.0-beta1`) to publish a pre-release.

## Refreshing the bundled database

The files in `Data/` are generated from the Forever Item Finder addon and are what users get with each update:

1. Update Forever Item Finder in your game folder.
2. `python tools/build_data.py "<path to>/ForeverItemFinder/Data/Items.lua"`
3. Check the diff, commit (`git commit -am "Update data to Forever Item Finder build X"`).
4. Tag a new version as above.

Spawn positions, mob levels and drop lists come from LootInsight at run time, so users get those from LootInsight's own updates.

A fully automatic data refresh is possible later by downloading the latest Forever Item Finder in CI, but it needs a CurseForge API key with download access and the upstream author's agreement.
