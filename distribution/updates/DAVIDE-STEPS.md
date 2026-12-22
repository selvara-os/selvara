# Publishing the update site: the steps only Davide can do

This file stays in the monorepo. It is not part of the public repository
`selvara-os/updates` (copy only the three items listed in step 2).

Nothing here has been done yet. Every step is one action. Where a step shows
a command, run it as written. Facts about GitHub and Cloudflare were
checked on 15 Nov 2026 against the pages named in each step.

## Part 1. The public repository

1. On GitHub, open the `selvara-os` organisation, choose **New repository**,
   name it `updates`, set it to **Public**, and tick nothing under "Initialize
   this repository" (no README, no .gitignore, no licence). Click
   **Create repository**.

2. In a terminal, make a clean folder with only the repository's files
   (from the main checkout, after the branch `wip/distribution` is merged):

       rm -rf ~/updates-repo && mkdir ~/updates-repo
       cp -r distribution/updates/.github distribution/updates/CNAME distribution/updates/README.md ~/updates-repo/

3. Turn the folder into a repository and commit:

       git -C ~/updates-repo init -b main
       git -C ~/updates-repo add -A
       git -C ~/updates-repo commit -m "Add the publishing workflow"

   Check that `git -C ~/updates-repo ls-files` lists exactly three files:
   `.github/workflows/pages.yml`, `CNAME`, `README.md`.

4. Push it:

       git -C ~/updates-repo remote add origin git@github.com:selvara-os/updates.git
       git -C ~/updates-repo push -u origin main

5. In `selvara-os/updates` open **Settings > Pages**. Under "Build and
   deployment", set **Source** to **GitHub Actions**. Do not choose a
   workflow template: ours already exists.
   Source: <https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site>

## Part 2. The address updates.selvaraos.org

6. Verify the domain for the organisation. This stops anyone else from
   pointing the domain at their own site. Open the organisation's
   **Settings > Pages** (not the repository's), click **Add a domain**, enter
   `selvaraos.org`, click **Add domain**. GitHub shows a TXT record.
   Source: <https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/verifying-your-custom-domain-for-github-pages>

7. In Cloudflare, open the `selvaraos.org` domain, **DNS > Records**, click
   **Add record** and fill in what GitHub showed:
   Type `TXT`, Name `_github-pages-challenge-selvara-os`, Content the value
   GitHub gave you. Click **Save**. Keep this record forever.
   Source: <https://developers.cloudflare.com/dns/manage-dns-records/how-to/create-dns-records/>

8. Back in the organisation's Pages settings, open the menu next to the
   domain, click **Continue verifying**, then **Verify**. If it says the
   record is not found yet, wait a few minutes and try again (GitHub says it
   can take up to 24 hours).

9. In Cloudflare, **DNS > Records > Add record** again, with:
   Type `CNAME`, Name `updates`, Target `selvara-os.github.io`,
   Proxy status **DNS only** (grey cloud, not the orange one), TTL `Auto`.
   Click **Save**. The target is the organisation's name plus `.github.io`,
   without the repository name and not the address shown in the Pages
   settings; there must be no other A, AAAA or CNAME record named `updates`.
   Sources:
   <https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/managing-a-custom-domain-for-your-github-pages-site>
   <https://docs.github.com/en/pages/getting-started-with-github-pages/securing-your-github-pages-site-with-https>
   About the grey cloud: GitHub asks for a DNS name that points at GitHub and
   issues the HTTPS certificate itself (Let's Encrypt) after checking that;
   Cloudflare says a proxied record answers with Cloudflare's addresses and a
   DNS only record answers with the real target
   (<https://developers.cloudflare.com/dns/proxy-status/>). The two pages
   do not mention each other, so "DNS only" is the safe choice and is our
   reading, not a sentence from either page.

10. Check the record from the terminal:

        dig updates.selvaraos.org +nostats +nocomments +nocmd

    The answer must show a CNAME to `selvara-os.github.io`. If it does not,
    wait and run it again.

11. In `selvara-os/updates` open **Settings > Pages**. Under **Custom
    domain** type `updates.selvaraos.org` and click **Save**. GitHub checks
    the DNS and asks Let's Encrypt for the certificate. A green check mark
    appears next to the domain when it is done (up to an hour). If it does
    not appear after several minutes, remove the domain, type it again and
    save. The `CNAME` file in the repository does nothing for a workflow
    deployment: this step is the real setting.

12. When it appears, tick **Enforce HTTPS** (it can take up to 24 hours).

## Part 3. The first publication

13. Build the packages and put them in the three channels (from the main
    checkout; the release key is read from
    `~/.local/share/selvara-dev/release-gnupg`, or from `RELEASE_GNUPGHOME`
    if you set it; the script refuses any other key than the one
    `selvara-base` ships):

        make packages
        build/scripts/publish-updates.sh add beta
        build/scripts/publish-updates.sh add nightly

    The stable channel stays empty until the first stable release.

14. Sign and pack the site:

        build/scripts/publish-updates.sh build

    It prints the checksum and writes `out/updates/release/site.tar.gz` and
    `out/updates/release/site.tar.gz.sha256`. It fails, and says why, if
    the site is over 900 MB, a file is over 95 MB or the key is wrong.

15. In `selvara-os/updates` click **Releases > Draft a new release**. In
    "Choose a tag" type `site-2026-11-15` (today's date) and choose
    **Create new tag on publish**, target `main`.

16. Drag both files, `site.tar.gz` and `site.tar.gz.sha256`, into the
    release's assets box. Wait until both show as uploaded.

17. Click **Publish release**.

18. Open the **Actions** tab, click **Publish the update site** on the
    left, click **Run workflow**, keep Branch `main`, type the tag
    `site-2026-11-15`, and click the green **Run workflow** button.

19. Wait for the run to turn green (two jobs, "build" and "deploy"). If the
    "deploy" job asks for an approval, approve it.

## Part 4. Checking that it works

20. Open <https://updates.selvaraos.org/> in a browser. It shows the update
    page with the key fingerprint.

21. In a terminal:

        curl -fsS https://updates.selvaraos.org/dists/canopy-beta/InRelease | head -n 8

    It must start with `-----BEGIN PGP SIGNED MESSAGE-----` and show
    `Suite: canopy-beta`.

22. On a SelvaraOS test system: **Software Update** in Settings, **Check
    Now**. Then, in a terminal on that system:

        apt-cache policy selvara-base

    The line "Candidate" must list `https://updates.selvaraos.org` as the
    source.

23. Check the nightly switch on the same system:

        selvara-nightly enable
        selvara-nightly status
        selvara-nightly disable

For every later publication, repeat steps 13 to 14, then 15 to 18 with a
new tag.

## If it goes wrong

- The "Check the SHA-256" step fails: the two files do not belong together.
  Upload the pair from the same `build` run.
- The "deploy" job fails with a message about the environment: open
  **Settings > Environments > github-pages** in `selvara-os/updates` and
  make sure the `main` branch is allowed to deploy.
- A bad build is already published: run `build/scripts/publish-updates.sh
  drop nightly` (or `beta`), then `build`, and publish again with a new tag.
