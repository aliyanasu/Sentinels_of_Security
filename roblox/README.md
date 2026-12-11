# Roblox scripts: the planet, the capsule hunt and the vault mission

These scripts run the mission from start to finish: the participant code, the mission briefing, **the capsule hunt on a tiny planet** (Stage 1), building a password around a passphrase in 60 seconds, the three attack waves playing **one at a time** against the vault, the Secured, Damaged or Breached outcome, and the debrief. They send the password to the Security API once, and save each play session for the UAT. They also include the **live strength meter**, which works on the player's device without calling the API.

Everything is built in code when you press Play, including the whole planet, the 10 capsules and the vault, so there is nothing to place by hand.

> **Already set up the core loop last time (PR 3)?** You only need to add the six new scripts and paste over four changed ones. Jump to [Updating to Stage 1: the planet and the hunt](#updating-to-stage-1-the-planet-and-the-hunt).

You will do this once, in about 20 minutes:

1. Start the Security API on your laptop.
2. Start a Cloudflare tunnel, so Roblox can reach your laptop over the internet.
3. Put the scripts into Roblox Studio.
4. Tell the scripts the tunnel address.
5. Turn on HTTP requests and add the API key as a secret.
6. Press Play and check that it works.

After that, each time you come back you only repeat steps 1, 2 and 4 (see [Every time you come back](#every-time-you-come-back)).

---

## What is in this folder

| File | What it is in Studio | Where it goes in Studio |
|---|---|---|
| `src/shared/Strength.luau` | ModuleScript named **Strength** | ReplicatedStorage > Folder **SoSShared** |
| `src/shared/Mission.luau` | ModuleScript named **Mission** | ReplicatedStorage > Folder **SoSShared** |
| `src/shared/PlanetInfo.luau` | ModuleScript named **PlanetInfo** | ReplicatedStorage > Folder **SoSShared** |
| `src/shared/Tuning.luau` | ModuleScript named **Tuning** | ReplicatedStorage > Folder **SoSShared** |
| `src/server/Config.luau` | ModuleScript named **Config** | ServerScriptService > Folder **SoSServer** |
| `src/server/SecurityApi.luau` | ModuleScript named **SecurityApi** | ServerScriptService > Folder **SoSServer** |
| `src/server/Passphrases.luau` | ModuleScript named **Passphrases** | ServerScriptService > Folder **SoSServer** |
| `src/server/Planet.luau` | ModuleScript named **Planet** | ServerScriptService > Folder **SoSServer** |
| `src/server/VaultWorld.luau` | ModuleScript named **VaultWorld** | ServerScriptService > Folder **SoSServer** |
| `src/server/VaultService.server.luau` | **Script** named **VaultService** | ServerScriptService > Folder **SoSServer** |
| `src/server/HuntService.server.luau` | **Script** named **HuntService** | ServerScriptService > Folder **SoSServer** |
| `src/server/ConnectionTest.server.luau` | **Script** named **ConnectionTest** | ServerScriptService > Folder **SoSServer** |
| `src/client/VaultUI.client.luau` | **LocalScript** named **VaultUI** | StarterPlayer > StarterPlayerScripts > Folder **SoSClient** |
| `src/client/Movement.client.luau` | **LocalScript** named **Movement** | StarterPlayer > StarterPlayerScripts > Folder **SoSClient** |
| `src/client/HuntHUD.client.luau` | **LocalScript** named **HuntHUD** | StarterPlayer > StarterPlayerScripts > Folder **SoSClient** |
| `src/server/ForestService.server.luau` | **Script** named **ForestService** | ServerScriptService > Folder **SoSServer** |
| `src/client/ForestHUD.client.luau` | **LocalScript** named **ForestHUD** | StarterPlayer > StarterPlayerScripts > Folder **SoSClient** |
| `src/server/CapsuleGate.luau` | ModuleScript named **CapsuleGate** | ServerScriptService > Folder **SoSServer** |
| `src/server/Dialogue.luau` | ModuleScript named **Dialogue** | ServerScriptService > Folder **SoSServer** |
| `src/server/ChallengeService.server.luau` | **Script** named **ChallengeService** | ServerScriptService > Folder **SoSServer** |
| `src/server/SideChallengeService.server.luau` | **Script** named **SideChallengeService** | ServerScriptService > Folder **SoSServer** |
| `src/client/Zipline.client.luau` | **LocalScript** named **Zipline** | StarterPlayer > StarterPlayerScripts > Folder **SoSClient** |
| `src/client/DialogueUI.client.luau` | **LocalScript** named **DialogueUI** | StarterPlayer > StarterPlayerScripts > Folder **SoSClient** |
| `default.project.json` | Rojo project file (only if you use Rojo) | not copied |
| `tests/strength.spec.luau`, `tests/mission.spec.luau` | Tests for Strength and Mission, run outside Roblox | not copied |

The file ending tells you the script type: `.server.luau` is a Script, `.client.luau` is a LocalScript, and plain `.luau` is a ModuleScript. In Studio, the name is the part before the first dot.

What each one does:

- **Strength**: the entropy maths (equations 1 and 2), the strength label, the password rules and the "fail all waves" result. Both the server and the meter use it.
- **Mission**: the words the game shows about the attacks: what each wave does, why a wave got in, how many capsules are left after each wave, the outcome titles and the debrief tips.
- **PlanetInfo**: the names of the zones and the 10 capsules, and the short device messages ("Capsule found! 3 / 10"). Rename anything here.
- **Tuning**: every number for how the Sentinel moves: speed, jump, double jump, roll, long jump, air dash, bounce and the animation springs. It is in ReplicatedStorage because movement runs on the player's device.
- **Config**: the tunnel address, the wave timings, the planet size and the hunt settings. **The main file you edit.**
- **SecurityApi**: sends requests to the API (`/health`, `/analyze`, `/uat/score`) with the API key, and retries once if the network fails.
- **Passphrases**: the same 1,024 words as `api/data/passphrases.txt`. It is generated, so don't edit it by hand (run `npm run build:roblox` in `api/` after changing the .txt file).
- **Planet**: builds the tiny planet when you press Play: a round floating island with eight zones, stepping-stone paths from the Vault to every zone, the landmarks (the Great Tree, the spaceship, the cliffs and the Sky Islet), and the 10 capsule spots. All from soft, rounded parts in muted colours.
- **VaultWorld**: builds the Data Vault on top of Vault Hill (a round stone drum with a gold ring, three shield stones and 10 capsule holders), fills the holders as capsules come home, and makes it react to each wave.
- **HuntService**: the server side of the hunt. It places the 10 capsules, picks one up when the player gets close, slots the carried ones into the Vault, and only lets the vault be locked once all 10 are home.
- **VaultService**: the server side of the mission. It picks the passphrase, runs the 60-second timer, sends the password to `/analyze` **once**, then plays the waves one at a time, keeps the attempts, and saves the session.
- **ConnectionTest**: when you press Play, it calls `/health` and prints in the Output window whether the API is reachable.
- **VaultUI**: every mission screen: welcome (participant code), briefing, "all 10 home", vault (timer, password box, live meter), the wave banner and vault status bar, the outcome, the debrief and the end screen. Restyle it later with your designs; keep the remote calls.
- **Movement**: the mission's world rules (water, goo, updrafts, bouncy mushrooms, fall resets, standing still on cards). The moves themselves come from the Roblox Platformer template (see below). Without the template, Movement falls back to its own springy movement: double jump with a flip, roll (Shift), long jump (jump while rolling), air dash (Shift in the air), bouncy mushrooms, updrafts, springy run and landing animations, and putting you back where you stood if you fall off the planet or into water or goo.
- **ForestService** and **ForestHUD**: the forest's rules and screen bits: the 3 goo shields, the glowing altar checkpoints, doors into the Burrow, the Hollow Tree and the Cliff, the moving stone platforms, the little lantern in dark places, and draining the goo once the Vault is secured.
- **ChallengeService** and **CapsuleGate**: the creatures and the capsules they guard: the Fuzzling trade (capsule 4), and the Peeper's hide-and-seek (capsule 9), with their idle bobbing and hopping.
- **Dialogue** and **DialogueUI**: talking to characters, Animal Crossing style. Walk up to a character and press **F** (the "Talk" prompt). The lines type out in a box at the bottom of the screen with a little voice blip; press F, Space or click to go on. You stand still while the box is open. Every character that matters uses this: the Fuzzlings, the Peeper, Breezy, and later Elder Rowan and the fun-fact critters.
- **SideChallengeService**: the two side challenges, Breezy's Race (Breezy the wind sprite and its Breeze Lift) and the Echo Stones. Winning one makes its capsule appear (8 and 7), and gives an achievement.
- **HuntHUD**: the capsule counter in the bottom-left corner, the short messages at the top, the capsules bobbing in place, and the picked-up capsules following you as little glowing orbs.

---

## Step 1: Start the Security API

You need **Node.js 20 or newer**. Check by opening a terminal (Windows: press Start, type `cmd`, press Enter) and typing:

```
node --version
```

If it says "not recognized" or a number below 20, install the LTS version from <https://nodejs.org> and open a new terminal.

Then, in the terminal, go to the `api` folder of this project. For example, if the project is in your Documents folder:

```
cd Documents\Sentinels_of_Security\api
```

The first time only:

```
npm install
copy .env.example .env
```

(On a Mac, use `cp .env.example .env` instead of `copy`.)

Open `api\.env` in Notepad (or any text editor). You need two long random strings, one for `API_KEY` and one for `HMAC_SECRET`. Run this command twice and copy each result into the file:

```
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

The file should look like this, with your own values:

```
API_KEY=3b1f...64 characters...
HMAC_SECRET=9c2e...64 different characters...
PORT=3000
```

> **Never share `.env` or commit it to GitHub.** It is already listed in `.gitignore`, so Git ignores it.

Now start the API:

```
npm start
```

You should see `Security API listening on http://localhost:3000`. **Leave this window open.** The API stops when you close it.

## Step 2: Start the Cloudflare tunnel

Roblox servers cannot reach `localhost` on your laptop. A Cloudflare "quick tunnel" gives your laptop a temporary public `https://` address for free, with no account.

Install `cloudflared` once. Open a **second** terminal window and run:

- **Windows:** `winget install --id Cloudflare.cloudflared` (then close and reopen the terminal)
- **Mac:** `brew install cloudflared`

If `winget` does not work, download the Windows installer from Cloudflare's downloads page: <https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/>.

Start the tunnel:

```
cloudflared tunnel --url http://localhost:3000
```

After a few seconds it prints a box with an address like:

```
https://quiet-river-sample-words.trycloudflare.com
```

Copy that address. **Leave this window open too.** Closing it closes the tunnel.

Quick check: paste the address followed by `/health` into your web browser, for example `https://quiet-river-sample-words.trycloudflare.com/health`. You should see:

```
{"error":"UNAUTHORIZED","message":"Missing or wrong x-api-key header."}
```

That error is good news: it means the internet can reach your API, and the API is correctly refusing requests without the key.

> A quick tunnel gets a **new address every time** you start it. That is why the address goes in one place (Config), so it is easy to update.

## Step 3: Put the scripts into Roblox Studio

Pick **one** of these two ways.

### Option A: copy and paste (easiest, no extra tools)

1. Open your place in Roblox Studio. Open the **Explorer** window (View tab > Explorer) and the **Output** window (View tab > Output).
2. Make the three folders:
   - Hover over **ReplicatedStorage**, click the **+**, choose **Folder**, and rename it `SoSShared`.
   - Do the same under **ServerScriptService**, and name it `SoSServer`.
   - Under **StarterPlayer**, open **StarterPlayerScripts**, add a Folder, and name it `SoSClient`.
3. For each row of the table in [What is in this folder](#what-is-in-this-folder):
   - Hover over the folder, click **+**, and pick the type it says (**ModuleScript**, **Script** or **LocalScript**).
   - Rename it to the name in the table (for example `Strength`). The names must match exactly, including capitals.
   - Open the file on GitHub (or on your computer), select all the text, copy it, and paste it over everything in the Studio script.

You should end up with this in the Explorer:

```
ReplicatedStorage
  SoSShared
    Mission             (ModuleScript)
    PlanetInfo          (ModuleScript)
    Strength            (ModuleScript)
    Tuning              (ModuleScript)
ServerScriptService
  SoSServer
    Config              (ModuleScript)
    ConnectionTest      (Script)
    HuntService         (Script)
    Passphrases         (ModuleScript)
    Planet              (ModuleScript)
    SecurityApi         (ModuleScript)
    VaultService        (Script)
    VaultWorld          (ModuleScript)
StarterPlayer
  StarterPlayerScripts
    SoSClient
      HuntHUD           (LocalScript)
      Movement          (LocalScript)
      VaultUI           (LocalScript)
```

When a file changes on GitHub later, paste the new version over the old one.

### Option B: Rojo (keeps Studio in sync with the files automatically)

Rojo copies the files into Studio for you every time you save, so Git and Studio never drift apart.

1. Install Rojo 7 by following <https://rojo.space/docs/v7/getting-started/installation/>. Install both the command-line tool and the Studio plugin.
2. In a terminal, go to the `roblox` folder of this project and run `rojo serve`.
3. In Studio, open the **Plugins** tab, click **Rojo**, then **Connect**.

The folders and scripts appear in the right places by themselves. Edit the `.luau` files in a code editor (VS Code works well), not in Studio, or Rojo will overwrite your changes.

## Step 4: Paste the tunnel address into Config

Open **ServerScriptService > SoSServer > Config** and replace the address on this line with the one from step 2:

```lua
API_BASE_URL = "https://quiet-river-sample-words.trycloudflare.com",
```

Keep the quotes and the comma. Keep the `https://`. Don't put a `/` at the end.

> Do **not** paste the API key into Config or any other script. Scripts end up in Git. The key goes in a Roblox secret (next step).

## Step 5: Turn on HTTP requests and add the API key

### 5a. Publish the place and allow HTTP requests

Experience Settings only work for a published place.

1. If you have not published yet: **File > Publish to Roblox**, and give it a name.
2. Open **File > Experience Settings** (on older Studio versions this is **Home > Game Settings**).
3. Click **Security** and switch on **Allow HTTP Requests**. Click **Save**.
4. Click **Avatar** and set **Avatar Type** (sometimes called **Rig Type**) to **R15**. Click **Save**. Everyone then plays with the same rig, which is the one the Platformer template's moves and animations are made for. Keep `FORCE_R6 = false` in Config.
5. While you are in Experience Settings, the plan recommends setting **Places > Max Players** (or **Basic Info**, depending on your version) to **1**, so each server holds one player's mission.

### 5b. Add the API key as a secret

Roblox keeps API keys in a **Secrets Store**, so the key never appears in a script. The game reads it with `HttpService:GetSecret("SOS_API_KEY")`. Secrets can only be used on the server, and only for the domain you allow (here `*.trycloudflare.com`, which covers every quick tunnel address).

In the terminal inside the `api` folder (stop the API with Ctrl+C first, or use a third terminal), run:

```
npm run roblox:secret
```

It prints your key in the two forms Roblox needs. Then:

**For testing in Studio (pressing Play):**

1. **File > Experience Settings > Security > Local Secrets.**
2. Add a secret with the **Name** `SOS_API_KEY`, the **base64** value the command printed, and the **Domain** `*.trycloudflare.com`.
3. If Studio shows a single text box instead of a form, paste the one-line JSON the command printed, for example: `{"SOS_API_KEY": ["bXlLZXk...", "*.trycloudflare.com"]}`.
4. Save.

Studio needs the base64 form of the key. If it is not base64, Roblox stops the request with a "Header has unallowed character" error.

**For the live game and Team Test:**

1. Open the Creator Hub (<https://create.roblox.com/dashboard/creations>) and click your experience.
2. Find **Secrets** in the left menu and click **Create Secret**.
3. Name: `SOS_API_KEY`. Secret: the **plain** key (exactly as in `.env`). Domain: `*.trycloudflare.com`.

Your laptop, the API and the tunnel must be running whenever someone plays. If you close any of them, players will see "Can't reach the vault server".

## Step 6: Test the connection

1. Check the two terminal windows are still running (the API and the tunnel).
2. In Studio, press **Play** (F5).
3. Look at the **Output** window. Within a few seconds you should see:

   ```
   [SoS] Checking the Security API at https://....trycloudflare.com ...
   [SoS] Connected to the Security API v0.1.0 (top1000=1000, rules=50000, passphrases=1024)
   ```

   and in the API terminal a line like `GET /health 200 1.2ms`.

   If you see `Could not connect` instead, the line after it says why. See [Troubleshooting](#troubleshooting).

4. Now play the mission. See [Playing the mission](#playing-the-mission) below for what each screen does and what to check.
5. Optional: open `api/var/sos.db` with **DB Browser for SQLite** (<https://sqlitebrowser.org>) to see the new rows in `session`, `attempt` and `wave_result`. There is no plaintext password anywhere in it.

## Playing the mission

### What you should see when you press Play

1. **Welcome.** A card over a soft, pastel sky. Type a participant code such as `TEST01` and click **Continue**. This screen is for your study, not the story: the code is how each player's results are stored without their name, and it shows the "never type your real password" warning before anyone types anything. Give each UAT participant their code on paper. Your character stands still while a card is up.
2. **Mission briefing.** The capsules have been scattered, how to move (WASD, Space to jump and double jump, Shift to roll and dash), and the three attacks that will come once you lock the Vault. Click **Start the hunt**.
3. **The hunt.** You stand on a sandy road in the **Landing Meadow**, between flower fields and fences, with a round cream-and-navy spaceship parked behind you. The world is bright and full: round and tiered trees, bushes, rocks, flowers, mushrooms, crystals and rolling hills everywhere. A **ring road** with lanterns loops through every zone, and straight roads run from each zone up **Vault Hill** to the Vault (a round stone drum with a gold ring, ringed by glowing standing stones). Wooden **signposts** at every fork point the way. In the bottom-left corner the **Sentinel device** says `Capsules 0 / 10`. Each capsule glows gold, bobs and spins, and has a faint column of light above it so you can spot it from far away. The first one is lying in the flowers just ahead and to the right of where you start.
   - Walk into a capsule to pick it up. A message says **"Capsule found! 1 / 10. Bring them to the Vault."** and the capsule follows you as a little glowing orb.
   - Walk up to the Vault: every capsule you carry flies into its holder at once, and the planet gets a little more colourful (it starts slightly grey and heals as capsules come home).
   - At the Vault with nothing to slot in, the device says **"The Vault hums softly. It is waiting for all 10 capsules."**
   - Fall off the edge of the planet, or step into the pond, and you pop back to where you last stood. Nothing is lost.
4. **All 10 home.** A card says **All 10 capsules are home!** Click **Lock the vault**: the 60-second timer starts now.
5. **Vault.** The screen shows the passphrase, for example `"acorn"`, the timer bar and the live meter. Type a password that contains it, such as `Acorn!23`. The **meter moves as you type**, with no network involved. Click **Confirm** or press Enter. If time runs out, whatever is in the box is used.
6. **The waves.** The camera swings round to the vault and each wave plays on its own, about 9 seconds each:
   - a banner at the top names the attack, says what it does and how fast it guesses, and shows example guesses scrolling past;
   - the drone fires at the vault's shield bubble;
   - the banner then says **BLOCKED** (with how long cracking would take) or **CRACKED** (with how long it took and why);
   - a cracked wave breaks one of the three shield stones above the door and on the status bar at the bottom, and 3 capsules float out of their holders.
7. **Outcome.** **VAULT SECURED** (all three blocked, 10 capsules kept, the shield glows green), **VAULT DAMAGED** (7 or 4 kept) or **VAULT BREACHED** (all 10 lost, the door blows open).
8. **Debrief.** The passphrase, the strength label from the API, what each wave did, how the first successful attack works in real life, and tips for a stronger password. Click **Try again with a new passphrase** for another attempt, or **Finish mission** to save. (In Stage 1, Try again goes straight back to the lock screen with all 10 capsules. Re-hunting the stolen ones comes in Stage 7.)
9. **Mission complete.** The API terminal shows `POST /uat/score 201`, and the Output window shows `[SoS] Session saved for TEST01`.

### How to move

The moves work like Roblox's Platformer template, with a springy, bouncy feel. You should see your avatar's arms and legs swing as you run, squash when you land hard, flip on a double jump and curl into a ball when it rolls.

| Move | Keyboard | Gamepad | Mobile |
|---|---|---|---|
| Run | WASD or arrow keys | Left stick | Thumbstick |
| Jump (hold for higher, tap for a short hop) | Space | A | Jump button |
| Double jump, with a flip | Space again in the air | A again | Jump again |
| Roll: a fast burst along the ground | Shift | X | **Dash** button |
| Long jump: low and very far | Shift, then Space while rolling | X, then A | Dash, then Jump |
| Air dash: a straight burst in the air | Shift in the air | X in the air | Dash in the air |
| Slow fall: drift down gently | Hold Space while falling | Hold A | Hold Jump |
| Wall bounce: kick off a wall, up and away | Jump at a wall, then Space again while touching it (in a narrow gap, tap Space each time you reach a wall) | A | Jump |

One double jump and one air dash per jump; landing gives them back, and so does an updraft. A jump still works a moment after you walk off a ledge, and a jump pressed just before landing still happens. **Pink-spotted bouncy mushrooms** throw you high into the air. **Goo** (the purple glowing liquid in the cave) and the pond water put you back where you last stood.

The table above is the mission's built-in fallback. **The game uses the Platformer template's movement on R15** (next section): its controls are the same keys, and Output says `[SoS] Using the Platformer template's movement.`

### Using the Roblox Platformer template's movement instead

The Platformer template has its own double jump, roll, dash and animations (idle included). You can use those instead of the mission's own movement. The mission's scripts notice the template and step aside: they only keep what the mission needs. That covers standing still while a card is up, water and goo, falling off the planet, the updraft and the bouncy mushrooms.

1. In Studio, **File > New**, and pick the **Platformer** template. It opens in a new tab.
2. In that tab, open **ServerScriptService > README**. It lists which scripts make up the template's movement.
3. Copy the movement from the template tab into your place. Do one service at a time: select the items, press **Ctrl+C**, switch to your place's tab, select the same service and press **Ctrl+V**.
   - **ReplicatedStorage > Platformer** and **ReplicatedStorage > Utility**. The mission spots the template by the **Platformer** folder's name, so keep that name.
   - **ServerScriptService > Platformer** and **ServerScriptService > Utility**.
   - **StarterPlayer > StarterCharacterScripts > CharacterLeanScript**.
   - **SoundService > Audio** (the move sounds).
   - **Don't copy** the template's level, its Baseplate, its checkpoints or its SpawnLocations. The planet replaces them.
4. **Use R15.** In your place, **File > Experience Settings > Avatar > Avatar Type: R15**, then **Save**. Check `FORCE_R6 = false` in **Config**, or R6 swaps would break the template's animations.
5. Press **Play**. Output should say `[SoS] Using the Platformer template's movement.` The template's own animations (dash and double jump, long jump, roll, recover, stun) and effects such as the landing dust come along inside the **Platformer** folder, so there is nothing else to set up. Moves now follow the template's controls (Shift rolls on the ground and dashes in the air), and you change their numbers in **ReplicatedStorage > Platformer > Constants**.

To go back to the mission's own movement, delete the template's scripts and the **Platformer** folder.

### Adding your own models (trees, rocks, Creator Store props)

There are two ways, and you can use both.

**1. Let the planet's scenery use your models.** In **ServerStorage**, make a folder called **SoSAssets**. Inside it, make any of these folders and drop models in:

| Folder | Replaces the built-in |
|---|---|
| **Trees** | round and tiered trees |
| **Rocks** | rocks |
| **Bushes** | bushes |
| **Flowers** | flower patches |
| **Mushrooms** | small scenery mushrooms (not the challenge mushrooms) |

When you press Play, the scenery across the whole planet is made from your models. Each copy is picked at random, turned, sized a little differently and set on the ground. Each model must be a **Model**, so group loose parts with **Ctrl+G**. Make it about the size you'd want a typical one to be next to your avatar. Scripts inside these models are removed. Any folder you leave empty keeps the built-in shapes. Challenge pieces (lily pads, ledges, the Great Tree, the mushroom steps) always stay built-in, so the jumps keep working.

**2. Place one-off models by hand.** The code never moves or deletes your models. It only removes the template's **Baseplate** and switches off **SpawnLocations**, so you start in the meadow. The catch: the planet only exists while the game runs. To see where things go:

1. Press **Play**. In the Explorer, right-click **Workspace > SoSPlanet** and choose **Copy**.
2. Press **Stop**. Right-click **Workspace**, choose **Paste**, and rename the copy **SoSPlanetPreview**. The code deletes it when the game starts, so it is only a guide.
3. Put your models in a Workspace folder called **SoSDecor** and **anchor** them: select them, then **Model > Anchor**.
4. Keep clear of the roads, the capsules and the challenge routes.
5. Delete **SoSPlanetPreview** before you publish.

**Sending your models to Claude as a style sample.** Right-click a model (or a folder of them) and choose **Save to File...**. Change the type to **.rbxmx** (the readable kind) and save. Then upload the file in the chat, or on GitHub into `roblox/assets/` with **Add file > Upload files**. From the file Claude can read the parts, colours, materials and sizes, and match the built-in shapes and palette to your style. Claude can't see what a mesh looks like from the file, so a screenshot alongside helps.

For Creator Store models, pick ones from verified creators. Delete any **Script** or **LocalScript** inside them, because free models sometimes hide harmful scripts.

### The low-poly world: a deep forest rising out of the Glitch Goo

Stage 1 is a compact, layered forest built in Edit mode from the low-poly packs
you dropped into the place, so it is saved with the place and you can move
anything by hand. Giant trunks, stumps and root islands rise out of a sea of
dark purple **Glitch Goo**; rope bridges, mushroom shelves and stone terraces
join the areas at the Mossy Crossing in the middle. The Vault is tucked away in
a misty glade on the east edge. Lighting is cozy and slightly
muted: late-afternoon sun, grey-lavender fog, about 20% less colour, dust motes
and falling leaves.

- The packs live in **ServerStorage > SoSAssets > Packs**. Nothing in them is changed.
- The ground (islands, paths and the hills round the edge) is a low-poly mesh of
  flat-coloured triangles, in the same style as the trees and rocks: grass on gentle
  slopes, earth on steep ones. It is one seamless surface with no cracks to fall
  through. It lives in `workspace.SoSPlanet.Ground`, in 64-stud chunks. Each chunk
  is drawn from the invisible `GroundShape` parts in the areas, so rebuilding an
  area redraws only the chunks it touches. To redraw all of it, run
  `require(...ForestBuilder).redrawGround()` the same way as the rebuild below.
  Don't edit the triangles by hand: they are redrawn on every rebuild.
- Rocks, boulders, the cliffs and Cliffside's terraces, the stone ledges, and the
  walls, floors and roofs inside the Hollow Tree, the Cliff and the Burrow are made
  the same way, from flat-coloured triangles. The builder places the pack rock
  models first and then swaps each one for a faceted rock of the same size.
- **ServerStorage > SoSTools > ForestBuilder** (a copy of `tools/ForestBuilder.luau`)
  builds `workspace.SoSPlanet`. To rebuild everything, run this in the command bar
  (View > Command Bar), in Edit mode:

  ```lua
  require(game.ServerStorage.SoSTools.ForestBuilder).build()
  ```

  One area can be rebuilt on its own too, for example `.landing()`, `.roots()`,
  `.lanternWalk()`, `.mushroomShelf()`, `.cliffside()`, `.hollowTree()` (also The
  Canopy and the climb inside it), `.theRock()` (the Cliff Hollow), `.crossing()`, `.vaultClearing()`,
  `.interiors()` (the Burrow), `.edge()` or `.lighting()`.
  `.refreshCheckpoints()` swaps every checkpoint for a fresh altar in place.
- `SoSPlanet.Markers` holds invisible parts: `Spawn`, `Vault`, `Capsule1` to
  `Capsule10`, and the door arrivals (`TunnelIn`/`TunnelOut`, `HollowIn`/`HollowOut`/`HollowBack`, `RockIn`/`RockOut`/`RockBack`). Moving a marker moves that capsule or arrival.
- Gameplay hangs on tags, not models (**ForestService** runs them):
  - `SoSGoo` (attribute `Top`): touching goo uses one of your **3 shields** (top-left)
    and puts you back where you last stood. With no shields left you are beamed to
    the nearest checkpoint you have reached; you keep every capsule and the shields refill.
    The goo stays full until the Vault is secured, then it drains.
  - `SoSCheckpoint` (attribute `Area`): checkpoints, short mossy stone altars with a
    crystal that lights up when you walk past. The hanging lanterns are only decoration.
  - `SoSDoor` (attribute `Target`): walk in to fade through to the marker.
  - `SoSMover` (attributes `Offset`, `Period`): a stone platform that glides back and
    forth while the game runs, carrying you with it.
  - `SoSDark`: an invisible box; inside it you carry a little lantern.

| Area | Where | What it is |
|---|---|---|
| Landing Ledge | south | Your ship, the start |
| The Roots | south-east, lowest | Easy hops between root islands, the clean spring, and a small grassy hill with a little wooden door hidden in its side (behind a bush and hanging roots): the way into the Burrow |
| Lantern Walk | west | Rope bridges between three giant trunks, lit by hanging lanterns |
| Mushroom Shelf | north-east | Shelf mushrooms spiralling up a huge trunk, the Fuzzling camp halfway |
| Cliffside | north-west | Stone terraces stepping up a cliff to the top terrace (Breezy's finish), a high ridge behind |
| Cliff Hollow | Cliffside's east end, by the Hollow Tree | The cliff's tallest buttress, with a wooden door at its foot (walk in to go inside) and a second door high on its side. You come out onto a stone ledge with capsule 5 on it: you can see it glowing from Breezy's terrace below, but the only way up is through the cliff. From the ledge a one-way zipline carries you back down to Breezy |
| Shroom Hop | over the goo north of the Vault Clearing | A winding path of eight bouncy mushroom caps from a stump at the glade's north edge to one big mushroom with capsule 10. Each cap bounces you up; steer in the air to land on the next |
| Mossy Crossing | centre | A small mossy knoll with a big old tree where five paths meet |
| Vault Clearing | east edge, hidden | A misty glade behind a gate of two huge dark trunks, reached only along the bank from the Mushroom Shelf. The Vault stands in a ring of rune stones, shaded by low canopies, with fireflies and glowing mushrooms |
| The Canopy | the treetops, highest | The Hollow Tree's leafy crown, thick enough to walk on, with a patch of glowberry bushes. Reached from the door at the top of the climb inside, or by the Breeze Lift |

The forest is a **web**: there is no single middle, and every area joins two to four
neighbours by real ground (the **Forest Paths**, `.links()`). Each link is a long grassy
bank of earth built up from the goo, rising and falling in low ledges you can walk, with
trees, rocks and plants along it. The goo only fills the hollows between.

| Area | Joins |
|---|---|
| Landing Ledge | The Roots, Lantern Walk, Mossy Crossing |
| The Roots | Landing Ledge, Mossy Crossing, Mushroom Shelf (and the Burrow) |
| Lantern Walk | Landing Ledge, Mossy Crossing, Cliffside |
| Cliffside / Cliff Hollow | Lantern Walk, Mossy Crossing, Hollow Tree |
| Hollow Tree | Mossy Crossing, Cliff Hollow, Mushroom Shelf (and The Canopy above, through the climb inside) |
| Mushroom Shelf | The Roots, Hollow Tree, Vault Clearing |
| Vault Clearing | Mushroom Shelf only (plus the tunnel burrow) |

Giant trunks fill the gaps between the banks (**Deep Forest**, `.forestFill()`, placed
only where they block nothing), so you can't see across the forest. There are no signposts.

**Enclosed (Stage 3).** The forest feels like a pocket of a much bigger jungle
(**Enclosure**, `.enclose()`): grassy hills step up all round the edge, a sheer rock
wall rises behind Cliffside, a wall of tall trunks stands on top, and their crowns,
with a dozen tall trees inside the forest, close the canopy overhead so only small
patches of sky show (about two thirds of the sky is covered). It is built just outside
whatever already exists, so it never covers a ledge or a challenge, and The Canopy
and the top of the Breeze Lift still see open sky. The light is
cozy and slightly muted, with soft light shafts through the gaps.

**Solid cliffs.** Every stone terrace, ledge and column is one solid rock with a flat
stone cap (two pieces), and the ridge behind Cliffside is three long rocks, instead of
stacks of small rocks.

**Close camera.** You can't zoom far out (StarterPlayer > CameraMaxZoomDistance = 22, also
set by ForestHUD), so the forest wraps round you like walking in a real one.

**Tidy for hand modelling.** The small scattered plants (ferns, grass tufts, flowers,
little mushrooms) and the lily pads are gone, and the builder no longer adds them
(`TIDY = true` near the top of the builder). Landmarks, trees, rocks and everything
you play with are kept, so you can model and dress areas by hand.

Secret rooms. You walk into a door and the screen fades, then you are in a room
built far off the map; a door in the room takes you back out. The outsides are just
a normal tree, rock and hill.
- **Inside the Cliff** (the door at the Cliff Hollow's foot): in the dark (you carry a
  little lantern) crystal ledges climb round the walls over a pool of goo, a stone
  platform glides across the middle, and a stone lift carries you up to the door at
  the top, which lets you out onto the stone ledge high on the cliff (capsule 5 and
  the zipline down are there). The door you
  came in by takes you back to the foot.
- **Inside the Hollow Tree** (the little door between two roots): much roomier than
  the trunk looks. Climb fungus steps, a rope and a wall-bounce gap (between the
  wall and a flat bark panel) up the inside to the top ledge, where capsule 6 waits by
  the door out onto The Canopy.
- **The Burrow** (the hidden door in the hill in The Roots): one round, dark room
  with hanging roots and glowing mushrooms. The glowing hum stone is in the middle,
  with five coloured Echo Stones round it; win and capsule 7 appears over the hum
  stone. The only way out is the same door you came in by.

### Where the capsules are

| # | Capsule | Where | How to reach it |
|---|---|---|---|
| 1 | Ship Capsule | Landing Ledge | By the ship's leg, next to where you start |
| 2 | Spring Capsule | The Roots | On the spring island. The last gap is wide: double jump |
| 3 | Lantern Capsule | Lantern Walk | Hanging on a lantern beside the second bridge. Dash off the bridge to grab it; a stump below catches a miss |
| 4 | Fuzzling Capsule | Mushroom Shelf | The Fuzzlings hug it at their camp halfway up. Talk to them (F), pick a Glowberry from the glowberry patch on The Canopy (F), bring it back and talk to them again to trade |
| 5 | Ledge Capsule | Cliffside | On the ledge outside the cliff's high door. Seen from below; reached only through Inside the Cliff |
| 6 | Hollow Capsule | Inside the Hollow Tree | At the very top of the climb inside, by the door out to The Canopy |
| 7 | Echo Capsule | The Burrow | Win the Echo Stones and it appears over the hum stone in the middle |
| 8 | Breezy Capsule | Cliffside, top terrace | Beat Breezy in the race up the terraces and it appears by the finish |
| 9 | Peekaboo Capsule | Mossy Crossing | The Peeper waits on the Mossy Crossing, near where the path from the Landing Ledge comes in. Talk to it (F) and it starts hide-and-seek: find it three times as it hides behind bushes and press F each time, then it puts the capsule back in the hollow log |
| 10 | Shroom Capsule | Shroom Hop | On the big mushroom at the end of the bouncy caps |

Suggested re-hunt order: 1, 2, 9, 3, 6, 10, 4, 8, 5, 7 (the Glowberry for
capsule 4 grows on The Canopy). Capsules 7, 8 and 9 stay hidden until you win
their challenge.

### Side challenges

Two, and each one is how you earn a capsule. Each also gives an achievement
(player attribute `Side_<id>`); the race keeps your best time (`SideBest_<id>`).

| Challenge | Where | What you do |
|---|---|---|
| Breezy's Race | Cliffside, first terrace | Talk to Breezy the wind sprite (F). After a 3-2-1 count, beat it to the top terrace (it takes 34 s). Win and capsule 8 appears by the finish. The first win also gives you a Breeze Lift there: ride it up, then slow-fall across to The Canopy |
| Echo Stones | The Burrow | Step on the glowing hum stone in the middle, then on the five coloured stones in the order they light up and sing (each has its own colour and note); 3 rounds. Step back on the hum stone to start over. Win and capsule 7 appears over the hum stone |

### Passwords to try

Replace `acorn` with your passphrase:

| Password | What should happen |
|---|---|
| `acorn` | Breached: every wave gets in |
| `acornpassword` | Breached: Wave 1 finds "password" in the top 1,000 list |
| `Acorn!23` | Damaged, 4 capsules kept: Wave 1 blocked, Waves 2 and 3 crack it |
| `Acorn_P@ssw0rd!` | Damaged, 7 kept: Wave 2 undoes the @ and 0 tricks and finds "password" |
| `Acorn!2024` | Damaged, 7 kept: Waves 1 and 2 blocked, brute force cracks it |
| `acornK7#mQ2!xLp9&` | Secured, all 10 kept |

Also worth testing: let the timer reach zero with an empty box (the vault is breached without calling the API, and the debrief explains why), and stop the tunnel then click Confirm (you see "Can't reach the vault server" and a Retry button).

### Tuning: size, speed and shortcuts for testing

In **Config** (ServerScriptService > SoSServer):

- `PLANET_SCALE`: the size of the planet. `1` matches the design doc (about 3 minutes to run straight across). Try `0.6` if it feels too big. Everything moves with it.
- `REQUIRE_ALL_CAPSULES`: set to `false` to skip the hunt while you test the lock screen: **Start the hunt** then goes straight to the **Lock the vault** card. Set it back to `true` before the UAT.
- `CAPSULE_PICKUP_RADIUS`, `VAULT_SLOT_RADIUS`: how close you must get to pick up a capsule and to slot them into the Vault.
- `FORCE_R6`: leave it `false`. The game uses R15 for the Platformer template. `true` swaps avatars to R6 when they spawn.
- `CAPSULE_BEACONS`: `false` hides the light columns above the capsules (harder to find).
- `WAVE_ATTACK_SECONDS`, `WAVE_RESULT_SECONDS`, `WAVE_INTRO_SECONDS` and `OUTCOME_SECONDS`: how long each part of the wave playback lasts.

In **Tuning** (ReplicatedStorage > SoSShared): `WALK_SPEED`, `JUMP_VELOCITY`, `DOUBLE_JUMP_VELOCITY`, `ROLL_SPEED`, `LONG_JUMP_FORWARD`, `AIR_DASH_SPEED`, `BOUNCE_VELOCITY`, the animation springs and the rest. Each line says what it does. Change a number and press Play again.

In **PlanetInfo** (ReplicatedStorage > SoSShared): the zone and capsule names, and the device messages.

## Updating to Stage 1: the planet and the hunt

**Already pasted the first version of this update?** Paste the new version over these **seven** scripts: **Planet**, **Movement**, **Tuning**, **PlanetInfo**, **HuntService**, **Config** and **VaultUI** (then put your tunnel address back in Config). Also set the avatar to **R15** (**File > Experience Settings > Avatar > Avatar Type: R15**, then **Save**) and add the Platformer template's movement ([steps](#using-the-roblox-platformer-templates-movement-instead)).

If you already set up the core loop (PR 3), you only need this. Your API, tunnel, secret and HTTP setting stay as they are.

**Getting a file's text from GitHub:** open the file on GitHub (in the `roblox/src/...` folders), then click the **Copy raw file** button (two overlapping squares, top right of the file). That copies the whole file, ready to paste into Studio.

1. Add **six new** scripts, exactly as in the table at the top (hover over the folder, click **+**, pick the type, rename it):

   | Name | Type | Folder | File |
   |---|---|---|---|
   | **PlanetInfo** | ModuleScript | ReplicatedStorage > SoSShared | `src/shared/PlanetInfo.luau` |
   | **Tuning** | ModuleScript | ReplicatedStorage > SoSShared | `src/shared/Tuning.luau` |
   | **Planet** | ModuleScript | ServerScriptService > SoSServer | `src/server/Planet.luau` |
   | **HuntService** | Script | ServerScriptService > SoSServer | `src/server/HuntService.server.luau` |
   | **Movement** | LocalScript | StarterPlayer > StarterPlayerScripts > SoSClient | `src/client/Movement.client.luau` |
   | **HuntHUD** | LocalScript | StarterPlayer > StarterPlayerScripts > SoSClient | `src/client/HuntHUD.client.luau` |

2. Paste the new version over these **four** existing scripts: **Config**, **VaultService**, **VaultWorld** and **VaultUI**.
3. In **Config**, put your current tunnel address back in `API_BASE_URL` (pasting the new file replaced it).
4. Check the Explorer matches the tree in [Option A](#option-a-copy-and-paste-easiest-no-extra-tools). Names must match exactly, including capitals, and the type matters: **HuntService** is a Script, **Movement** and **HuntHUD** are LocalScripts.
5. Set the avatar to R15: **File > Experience Settings > Avatar > Avatar Type: R15**, then **Save** (on older Studio, **Home > Game Settings > Avatar**). Then add the Platformer template's movement ([steps](#using-the-roblox-platformer-templates-movement-instead)).
6. Press **Play**. See [What you should see when you press Play](#what-you-should-see-when-you-press-play).

You don't need to delete anything from your place. When the game runs, the code removes the template's **Baseplate**, switches off any other **SpawnLocation** so you land in the Landing Meadow, and ignores an old `VaultSpot` part if you made one (you can delete it). Your saved place is not changed by this.

Coming from the even older API test screen? Also add **Mission** (ModuleScript, ReplicatedStorage > SoSShared, `src/shared/Mission.luau`).

With Rojo (Option B), just pull the new files: `rojo serve` picks them up by itself.

## Every time you come back

1. Terminal 1, in `api`: `npm start`
2. Terminal 2: `cloudflared tunnel --url http://localhost:3000`
3. Copy the new `https://....trycloudflare.com` address into **Config** in Studio (and publish again if you test the live game).

The secrets and the HTTP setting stay saved; you don't need to redo step 5.

## Troubleshooting

| What you see in Output | What it means | What to do |
|---|---|---|
| `Set API_BASE_URL in ... Config` | Config still has the example address | Step 4 |
| `HTTP requests are off` | Allow HTTP Requests is off | Step 5a, then press Play again |
| `Could not read the secret "SOS_API_KEY"` | No secret with that name for this place | Step 5b. Check the name is exactly `SOS_API_KEY` and the domain is `*.trycloudflare.com` |
| `not usable in a header` or `unallowed character` | The Studio local secret is not base64 | Use the base64 value from `npm run roblox:secret` |
| `The API rejected the key` (401) | The secret does not match `API_KEY` in `.env` | Run `npm run roblox:secret` again and re-enter it. If you changed `.env`, restart `npm start` |
| `HttpError: ...` / `ConnectFail` / `HTTP 502` / `HTTP 530` | Roblox can't reach your laptop | Check both terminal windows are running, and that Config has the **current** tunnel address. Try `/health` in a browser (step 2) |
| `Number of requests exceeded limit` | More than 500 requests a minute | Should not happen, since there is one request per password. Check nothing is calling the API in a loop |
| `Infinite yield possible on ... WaitForChild("PlanetInfo")` (or `Tuning`, `StartHunt`, `HuntEvent`, `SoSCapsules`) | A new script is missing, misnamed, in the wrong folder, or the wrong type | Step 1 of [Updating to Stage 1](#updating-to-stage-1-the-planet-and-the-hunt). `StartHunt`, `HuntEvent` and `SoSCapsules` come from **HuntService**, which must be a **Script** |
| No planet, just sky, and you fall | **Planet** or **HuntService** is missing, or an error stopped it | Look for the first red line in Output: it names the script and line |
| **Start the hunt** does nothing, or you can't move after it | **VaultUI** is still the old version | Paste the new VaultUI over it |
| You can move during the welcome screen, Shift does not roll, or Space does not double jump | **Movement** is missing, is a Script instead of a LocalScript, or is the old version | Paste the new Movement as a **LocalScript** in SoSClient. Output should say `[SoS] Movement ready` |
| `[SoS] Movement ready (...)` instead of `Using the Platformer template's movement` | The template's **ReplicatedStorage > Platformer** folder is missing or renamed | Copy it in again ([steps](#using-the-roblox-platformer-templates-movement-instead)) |
| The template's animations look stiff or broken | The avatar type doesn't match the template's | Step 4 of [Using the Roblox Platformer template's movement](#using-the-roblox-platformer-templates-movement-instead) |
| Your avatar turns blocky (R6), or the template's animations look broken | `FORCE_R6` is `true` | Set `FORCE_R6 = false` in Config and Avatar Type to **R15** |
| The game feels slow on an older laptop | The full-size planet has about 11,000 parts (most are small decorations) | Set `PLANET_SCALE = 0.6` in Config |

## How it works (for Chapter 4)

### Phase 1, the Hunt

```
Press Play  ──►  Planet (server) builds the island, zones, paths and landmarks
                 HuntService (server) places the 10 capsules; VaultWorld puts the vault on Vault Hill
Start the hunt ──► StartHunt (RemoteFunction): capsules reset, player moved to the Landing Meadow
Every 0.1 s, HuntService checks where the player really is:
   near a capsule  ──►  picked up: player attributes CapsulesFound / CapsulesCarried, HuntEvent "picked"
   near the Vault  ──►  carried capsules slot in: CapsulesCollected, VaultWorld fills holders, HuntEvent "slotted"
   10 home         ──►  HuntEvent "allHome"  ──►  VaultUI offers "Lock the vault"  ──►  OpenVault (below)
Movement (LocalScript)  world rules with the Platformer template's movement (screens, water, goo, updrafts, bouncy caps, fall reset); fallback controller without it
HuntHUD (LocalScript)   capsule counter, messages, bobbing capsules and follow orbs (drawing only)
```

- **Never trust the client, again.** Pickups are decided on the server from the character's real position, so a player cannot claim a capsule from across the map, and `OpenVault` refuses until the server's `CapsulesCollected` is 10.
- **The movement runs on the device**, as Roblox intends for a player's own character, so it feels instant. It changes speed, jump and velocity only; it never touches the capsules.
- **No death, only reset.** Falling off the planet or into the pond returns the player to the last spot they stood on.

### Phase 2, the Lock

```
Player types  ──►  VaultUI (LocalScript)
                    │  live meter: Strength.estimate() on the device, no network
                    │  draft text to the server a few times a second (RemoteEvent)
                    ▼
                  VaultService (Script, server)
                    │  Confirm, or timer zero: ONE call
                    │  then plays Wave 1, 2, 3 one at a time ──► VaultEvent to VaultUI (banner, status bar)
                    │                                         ──► VaultWorld (the vault in the Workspace reacts)
                    ▼
                  SecurityApi  ── HTTPS + x-api-key secret ──►  Cloudflare tunnel  ──►  Express API on the laptop
                    ▲                                                                   │ POST /analyze
                    └──── entropy, label, 3 waves, vault outcome, password_hmac ◄───────┘
                    │
                  Finish, or player leaves: POST /uat/score with HMACs only, never passwords
```

Rules this follows from the plan:

- **Never trust the client.** The timer, passphrase, attempts and results live on the server. The LocalScript only draws, and every value it sends is checked.
- **One HTTP call per password.** The meter is local; only Confirm or timer zero reaches the API. The API returns all three waves at once, but the server holds the result back and plays the waves one at a time, so the player experiences them in sequence. The client only receives the full result for the debrief, after the last wave.
- **Timer zero** submits whatever the player typed. Empty input, or input without the passphrase, fails all three waves without calling the API, and is saved with `password_hmac` missing (stored as null).
- **HTTP failure:** one automatic retry, then "Can't reach the vault server" with a Retry button. No made-up results. The timer stops once a password is sent, so a slow network never costs the player time.
- **Retry** gives a new passphrase as a new attempt in the same session. **Finish** (or leaving the game) saves the session.
- **No plaintext anywhere.** The password exists only in server memory and the HTTPS request. Output never prints it; the client never receives the HMAC.
- **The meter is an estimate.** It cannot see the attack word lists, so a password like `froggypassword` can look Fair on the meter and still be cracked by the rule-based wave. The label the player keeps comes from the API.

## Checking the Luau code (optional)

`tests/strength.spec.luau` checks Strength against the test vectors in the API README, and `tests/mission.spec.luau` checks the capsule and shield counts per wave and the debrief tips. With the Luau command-line tool (<https://github.com/luau-lang/luau/releases>) installed:

```
luau roblox/tests/strength.spec.luau
luau roblox/tests/mission.spec.luau
```

They print `All Strength checks passed.` and `All Mission checks passed.`
