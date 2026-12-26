# Security policy

## Reporting a vulnerability

Please report a vulnerability in cat(a)log (the phone app, the desktop, the release
files, the F-Droid repository, the Homebrew formula and cask, and the Scoop manifest)
privately, through GitHub's
[private vulnerability reporting](https://github.com/paxel/cat-a-log/security/advisories/new)
(the repository's **Security** tab, **Report a vulnerability**). Do not open a public issue,
pull request or discussion for it.

Include what is affected (version, platform, the file or the sync path), how to reproduce it
(a sample bundle, backup or pair code helps most), and what an attacker gains, for example
code execution from a crafted bundle, data read or written through an in-person session or a
sync folder, or a catalog changed without the owner's key. The report and its fix are
discussed in that advisory, which stays private until a release with the fix is out.

## What is already checked

Every pull request runs CodeQL (the desktop's Rust, the Android Kotlin and the workflows), a
scan of every lockfile for known vulnerabilities and licences (OSV-Scanner), SonarQube Cloud,
and the fuzz targets of the parsers that read untrusted input: bundles and backups, what a peer
sends over the network, pair codes, share QR codes and key records. OpenSSF Scorecard analyses
the summer branch weekly.
The CodeQL and Scorecard findings are the repository's code scanning alerts, SonarQube
Cloud's are on its project page; a report does not need to repeat them.

## Verifying a release

Every file of a GitHub release carries SLSA build provenance, signed with Sigstore. The signer
is the shared workflow of paxel/gates that every paxel repository releases through, so a check
names it:

```sh
gh attestation verify <file> --repo paxel/cat-a-log \
  --signer-workflow paxel/gates/.github/workflows/provenance.yml
```

The same provenance is a file of the release, `catlog-<tag>-provenance.sigstore.json`, for a
check without GitHub's API (`--bundle <file>`), next to a CycloneDX SBOM of the source.
