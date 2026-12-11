# Blip on Google Play: closed testing

Blip for Android is a **closed beta**. The `Play` workflow (`.github/workflows/play.yml`) uploads bundles to
the **closed-testing track** (Play's default track, named *Alpha*, which the API calls `alpha`), and the
testers are limited to one Google group. It cannot touch internal testing or production.

- Group: <https://groups.google.com/g/appsbyblaine-testers>. In the repo, site and README its name is
  **Apps By Blaine Testers**. The owner calls it "my apps by blaine", so if the group's name in Google Groups
  is different, change the name in the copy, not the URL.
- Testers' opt-in link: <https://play.google.com/apps/testing/com.blainemiller.blip>
- Testers' steps: join the group, opt in with the same Google Account, install from Play, and stay opted in for
  14 days. The APK on GitHub still works without any of that.

## One-time Play Console steps (by hand, by the app owner)

1. Open <https://play.google.com/console> and choose the **Blip** app (`com.blainemiller.blip`).
2. In the left menu choose **Test and release → Testing → Closed testing**.
3. Find the track named **Alpha** (it exists by default) and choose **Manage track**. Use Alpha: the workflow
   uploads to that track only. (A track made with **Create track** would need its name set in `play.mjs`.)
4. Open the **Testers** tab.
5. Choose **Google Groups**, not "Email lists". Enter the group's email address, normally
   `appsbyblaine-testers@googlegroups.com` (confirm it on the group's page in Google Groups), and press
   **Save changes**. Play only accepts a group address, never the group's web URL.
6. (Optional) In **Feedback URL or email address**, enter an address or the repo's issues page, then **Save**.
7. Back on **Closed testing → Alpha**, set **Countries / regions** under the **Countries/regions** tab to the
   places you want (add all, or the ones you ship to), then **Save**.
8. Make sure the store listing, content rating, data-safety form and target audience in **Dashboard** are all
   complete: Play refuses to roll out a closed test until they are.
9. Upload a build: run `gh workflow run play.yml -f action=bundle -f run_id=<Android run> -f commit=true`. It
   creates a **draft** release on *Alpha*.
10. In **Closed testing → Alpha → Releases**, open the draft, press **Edit release**, add release notes, press
    **Next**, then **Save**, and **Go to publishing overview**. Under **Changes not yet sent for review**,
    press **Send changes for review**. Google's review of the first closed release can take a few days.
11. After it is approved, on the **Testers** tab copy the **opt-in URL** (**How testers join your test →
    Copy link**). It must equal the link above; if it does not, tell the person updating the site.

For a broad (open) release later, Google requires the closed test to have run for 14 days with the minimum
number of opted-in testers first. That is the "stay opted in for 14 days" the site asks of testers. Promoting to
production is a separate, deliberate step in Play Console; the workflow never does it.
