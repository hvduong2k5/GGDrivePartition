# AUTO-04 pure unseen stable release policy

Load scripts/update.ps1, use `Test-UnseenUpstreamRelease -Latest <fresh direct UPD-02 result> -State <direct normalized AUTO-03 read> -LatestCommit <independently authenticated lowercase 40-hex tag commit> -Profile <core|plus> -PatchDigest <reviewed lowercase 64-hex patch digest>`. UPD-02 supplies exact stable release metadata, not commit/digest; caller must resolve and authenticate separately. AUTO-04 reads no file and does not perform GET, patch, lease, retry, state write, schedule, build, install, release or publish. Output is policy decision only; no provenance or freshness independently asserted.

| Input | Status / decision |
| --- | --- |
| Latest newer stable tag; prior known PASS/FAIL same profile | PASS / Evaluate |
| Same tag+commit+profile, new reviewed patch digest; prior PASS/FAIL | PASS / Evaluate (different candidate, not retry) |
| Exact tag+commit+profile+patch digest with prior PASS or FAIL | PASS / AlreadyEvaluated, no repeat |
| Older stable tag or same stable tag rewritten commit | FAIL / Reject |
| Draft/prerelease/custom tag/noncanonical stable suffix | FAIL / Reject |
| Missing/corrupt state, missing identity, bad metadata, profile mismatch, stale checked_at before state evaluation | BLOCKED / Hold |
| Prior SKIP/BLOCKED | BLOCKED / Hold, even if latest identity differs; separate approved retry/bootstrap policy required |

Numeric comparison uses accepted UPD-03 Compare-ReleaseVersions (Current=previous auto state tag, Latest=stable upstream tag) not lexical. Exact tag syntax from UPD-02, exact six metadata and seven versioned AUTO-03 fields, UTC timestamps. Relative timestamp check is deterministic; it does not independently prove newest current upstream release. Caller must supply fresh direct metadata and independently verified tag commit/patch digest; identity change alone is not authority to build. NeedsEvaluation true only for Evaluate. RetryAuthorized always false; no duplicate lease is granted by this function. AUTO-05/08 later implement dedupe/manual retry. A state that is missing, corrupt or unresolved never becomes unseen automatically.

Dependency #250 AUTO-03 accepted (source blob 708cd27315c68e5115cd140b4d1da290721588c3, report 91b2a7dba6ce84a1f6102d394ee686b5497cfd26), actual synthetic TEST branch cross-run only, not production state. #214 UPD-03 raw closed completed, source/report exact pins verified on accepted merge and current main; pure source consumes the accepted comparator API. No production trigger or state storage enabled.

Actual Windows ordinary unit tests exercise all decision paths with explicit synthetic, immutable in-memory inputs via accepted facade, numeric 1.9→1.10 and rollback, terminal PASS/FAIL, distinct patch digest, rewrite, invalid latest/state/profile/commit/digest, draft/prerelease, stale observation, missing state, unresolved SKIP/BLOCKED and no side effects. This is pure policy acceptance only, no new official latest GET, real state, scheduler or release.

## Accepted exact dependency pins
UPD-03 merge6d50e2e1b992fa7fc92625690d41c72601616b50, report Git c44bea940ffc5f7386d08e8093b67a3a780d2e4b 18971 canonical bytes/284 LF SHA ab9c4a6e0efcbba2128a15fb19e4fd7d4f62cf0c543b250ff457eb4ce5cc0590, source42bacf2551e0073f9330e5f0e419f7ae282aafb9 SHA d8cb0272bdbb1cb1f26caa4b4f5d43d2cd3aaf8b426338560e107f1ba51a4381, test343f18114e78e7b0a44cc2889a2bca318408d025 SHA a688bf330ba20d4dc211cf8cb5115a270659cbd4413ef932166a4b1f94afcb0c. Source ordinary run52830195466/job163537705893/art18273619355, final ordinary exact eb648e600660b20fc9bb183b5510ef5825c8747b/run52831395606/job163541759018/art18274034880 SHA afae770f34142d3b714c47e68ea54ae8bdffdedf2a171f9e6e13f0c4085c2930 success. Final actual JSON equals exact source report actual historical evidence, three stock/Core/Plus comparisons equal, 25 semantic cases/59 malformed refusals. No current upstream or installed-state freshness claim.

AUTO-03 accepted exact report SHA bb09e8fe119e4759a4d625cc1ce8c76550a6a37291932c2b300b3a5d65a00251 (Git 91b2a7dba6ce84a1f6102d394ee686b5497cfd26), source SHA 0a8fa0c3a9f516b2fa2dabb97126669613ed40b4fb179444713d9e47f1eb0c39 (Git 708cd27315c68e5115cd140b4d1da290721588c3), actual test branch producer52763996545/consumer52764582305 distinct runs same exact synthetic state bytes. Unit test reads only these fixed, guarded historically accepted dependency pins via trusted checkout helpers, never real state or new GET. Ordinary Windows CI #252 still required.
