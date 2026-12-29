# leak-check

The one leak check of a draft that may become public, shared by `public-post` and `contribution-post`.

`sh scripts/check-post.sh <draft> <pull request link or -> <private yes|no>` prints `clean` and the path of a neutral copy. Otherwise it prints one line on stderr: `public-post PP1` for a leak, `PP2` when the check did not run. Set `CHECK_TELLS` to a script to also check the draft's wording.

`scripts/failure.sh` is the one way a script fails: one line with the cause, the next step and the run code.

## License

[PolyForm Shield 1.0.0](LICENSE).
