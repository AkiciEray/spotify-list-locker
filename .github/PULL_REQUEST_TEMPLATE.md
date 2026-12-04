# Pull request

## Summary

Describe the problem and the change. Link related issues with `Fixes #...` when
applicable.

## Type of change

- [ ] Bug fix
- [ ] New feature
- [ ] Documentation
- [ ] Refactor / maintenance
- [ ] Linux beta

## Testing

Describe how you tested the change. Include the commands you ran and the
scenarios you checked manually.

- [ ] PowerShell files parse without errors.
- [ ] `Invoke-ScriptAnalyzer -Path . -Recurse -Severity Error,Warning` was run.
- [ ] `shellcheck linux/spotify-list-locker.sh` was run (Linux changes).
- [ ] I tested the relevant items from `CONTRIBUTING.md`.

## Checklist

- [ ] The change is focused and does not include unrelated refactors.
- [ ] User-facing strings exist in both English and Turkish tables.
- [ ] Documentation and `CHANGELOG.md` are updated when behavior changes.
- [ ] No `config.json`, `guard.log`, tokens, Client Secrets, or personal
      playlist IDs are included.
- [ ] The change keeps Windows PowerShell 5.1 compatibility.
