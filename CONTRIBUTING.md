# Contributing

Thanks for helping. This is a small hobby project for one laptop model.

* Open an issue before large changes.
* Keep everything in the repository in **English**. Comments, docs and messages too.
* Never add Apple software (installers, updates, system kexts or images), disk images, logs, photos, or anything containing serial numbers, MAC or IP addresses, user names, Wi-Fi names or keys.
* Mark anything not verified on hardware as **untested** or **hypothesis**.
* Scripts that run on the Mac side must stay compatible with the Python 2.6 and Bash 3.2 of Mac OS X 10.6. Run `tools/check_py26.py` and `tools/checkprivatedata.sh` before opening a pull request, plus `bash -n` and `shellcheck` on shell scripts.
* Use pull requests; the main branch is protected and merges are squashed.
* `scripts/linux/fetchkexts.sh` is a maintainer tool: it re-creates `kexts/` from the upstream sources and checks it against `config/kexts.sha256`. Users never need it.
