# Profile Overview

Boot an iPhone Simulator with the Xcode version used for simulator regression. Fetch the baseline tag, then run this from the candidate checkout.

```sh
python3 Scripts/profile-overview.py \
  --device YOUR_SIMULATOR_UDID \
  --output /tmp/tendelm-overview-profile
```

The script compares `v1.0.14` with `HEAD`. Use `--baseline-ref` or `--candidate-ref` to select other commits. The candidate uses the Overview row preparation introduced in 1.0.15. Use `--only data` or `--only ui` to run one set of measurements.

Each build uses the Release configuration. The script enables testability and the existing UI-test store isolation, then stages the same fixture and tests in temporary worktrees. The fixture seeds eight habits across three years with daily, every-N-days, fixed-weekday, and rolling-week schedules, including counter, timer, and negative habit types.

| Scenario | Measurement |
| --- | --- |
| Open Overview | From the first Overview tab tap to an actionable current-day cell |
| Switch back to Overview | From the Overview tab tap after leaving for Time Since to the same actionable cell |
| Log a value | From a counter increment tap to the changed value in the editor |
| First data preparation | Building the Overview rows and metrics with a fresh cache |
| Same data again | Building the same rows and metrics a second time |
| One edited value | Building rows and metrics after changing a completion's value while keeping its ID |

Each native measure includes XCTest interaction and accessibility waits. The data measures isolate row and metric preparation using the shipped score, streak, and frequency calculators. They also assert output parity with the original path. Compare the three native samples and five data samples per revision in `comparison.json` alongside the medians printed by the script. Keep the simulator, Xcode, and machine fixed for both revisions. The output directory also contains build logs and XCTest result bundles.
