# Word list sources

| File | Used by | Source |
|---|---|---|
| `top1000.txt` | Wave 1, dictionary attack | First 1,000 entries of `xato-net-10-million-passwords-100000.txt` from [SecLists](https://github.com/danielmiessler/SecLists) (MIT licence), lowercased and de-duplicated |
| `rules50k.txt` | Wave 2, rule-based attack | First 50,000 entries of the same file. It starts with the top 1,000, in the same order, so ranks match |
| `passphrases.txt` | The game's required passphrase, and \|D\| = 1,024 in equation (2) | Written for this project: 1,024 child-safe, lowercase words of 4 to 8 letters (animals, food, nature, space, objects), none of them in `top1000.txt` |

Both attack lists are ranked, most common first. A list match sets time-to-crack to rank / attack rate.

## Using the Kaggle Bruteforce Database instead

The technical report cites the Kaggle "Bruteforce Database - Password Dictionaries" [23]. To switch, download it, pick a ranked list with at least 50,000 entries, and run:

```
npm run build:wordlists -- path/to/ranked-list.txt
```

This rewrites `top1000.txt` and `rules50k.txt`. Then run `npm test`: the test vectors assume `123456` and `password` are in the top 1,000, which holds for every common leak list.

If you change `passphrases.txt`, keep it at 1,024 words or set `PASSPHRASE_DICT_SIZE` in `.env` to the new size, and copy the same list into the Roblox game so both sides agree.
