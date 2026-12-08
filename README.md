# LeyraWishExport

Version 1.0.0

Exports your Genshin Impact wish history to a JSON file for Leyra.

Originally created for [Leyra.org](https://leyra.org).

> Unofficial fan project, not affiliated with or endorsed by HoYoverse. It does not modify game files. Use at your own risk.

## How to export

1. Start Genshin Impact and log in.
2. Open the **Wish** menu and click **History**. Wait until the list has loaded.
3. Open **PowerShell** from the Start menu (not as administrator).
4. Paste this command and press **Enter**:

```powershell
iex (irm "https://raw.githubusercontent.com/Leyra-org/LeyraWishExport/aa73f6ff896c73c14b5709b1a95299464179b316/LeyraWishExport.ps1")
```

5. Wait until all banners are loaded. The folder with your file opens automatically.
6. On [Leyra.org](https://leyra.org), go to **Wish Counter → Import** and select your file in `Downloads\Leyra`, named `Leyra-Wish-History_<your UID>_<date>.json`. Choose the newest one.

If Genshin or the Wish History is not open yet, the script waits and continues automatically. Press **Q** to quit.

If you played with more than one account, the script asks which UID to export. Each account gets its own file.

The command loads the script into memory and runs it. The script itself is not saved on your PC. You can read the code [here](https://github.com/Leyra-org/LeyraWishExport/blob/aa73f6ff896c73c14b5709b1a95299464179b316/LeyraWishExport.ps1) before running it.

You may close the game after step 2. The export works as long as the cached link is still valid.

## Troubleshooting

| Problem | Solution |
|---|---|
| The script keeps waiting | Open Genshin, then the Wish menu and click **History**. The script continues on its own. Press **Q** to quit. |
| Link expired or invalid | Close the History, open it again and retry. |
| Older wishes are missing | The game only keeps a limited period of history. |
| Symbols look like boxes | Use Windows Terminal. |

## Privacy

- **Reads:** the game log and web cache (to find the wish history link), and checks whether Genshin is running.
- **Sends:** requests with your temporary authkey to HoYoverse only.
- **Saves:** `Downloads\Leyra\Leyra-Wish-History_<UID>_<date>.json` (UID and wishes: id, banner, item id, time, name, type, rarity).
- The game cache is only read, never copied, changed or deleted.
- Item names are requested in English on the global server, whatever language your game uses. The China server stays in Chinese.
- The script itself is not saved on your PC. It does not save the link or authkey. Nothing is sent to Leyra by the script.
- If OneDrive or another service syncs your Downloads folder, the files get uploaded there. The script warns you when it detects OneDrive.
- Every day gets its own file. A second export on the same day replaces the first. Delete old files you no longer need. Do not share these files publicly, they contain your UID.
