# Checking the conversation store migration against the released app

The 4.0 store (version 2 of the schema, `AIGoodbye/Models/ChatSchema.swift`) must open
every store a released version wrote. Two checks use the released code itself, not a
copy of its models. Both need a checkout of the released commit, because the two Swift
files in this folder only compile against it. They are kept here, outside the Xcode
project, so they can be run again when the schema changes.

Released commit used: `1b8f63a` on `release/3.0` (3.6.17).

## 1. The fixture the unit tests open

`AIGoodbyeTests/Fixtures/store-3.6.17.sqlite` and `store-3.6.17-manifest.json` were
written by `StoreFixtureGenerator.swift`: a store created with 3.6.17's own model
classes, opened the way its ConversationManager opens it, and a list of every value
put in. `ChatStoreMigrationTests` opens a copy with the new manager and compares
every value.

To write them again:

```
git worktree add --detach ../old 1b8f63a
cp AIGoodbye/store-migration/StoreFixtureGenerator.swift ../old/AIGoodbye/AIGoodbyeTests/
cd ../old/AIGoodbye
xcodebuild test -project AIGoodbye.xcodeproj -scheme AIGoodbye -destination "id=<SIM>" \
  -only-testing:AIGoodbyeTests/StoreFixtureGenerator
# result: /tmp/aig/wt2-fixture/store-3.6.17.store and manifest-3.6.17.json
```

Copy the `.store` file (the `-wal` file is empty after the save) and the manifest
into `AIGoodbyeTests/Fixtures` under the names above.

## 2. The update on a simulator, with the app's real store

`SeedRealStore.swift` runs inside the 3.6.17 app and fills the app's real store
through 3.6.17's ConversationManager: a chat with a picture file, a chat with a stored
document, folders, one of them locked through the old lock API (which writes a
Keychain item). It writes `/tmp/aig/wt2-sim/manifest.json`.

```
# in the 3.6.17 checkout
cp <repo>/AIGoodbye/store-migration/SeedRealStore.swift AIGoodbyeTests/
xcrun simctl uninstall <SIM> com.aigoodbye.AIGoodbye
xcodebuild test -project AIGoodbye.xcodeproj -scheme AIGoodbye -destination "id=<SIM>" \
  -derivedDataPath <old-dd> -only-testing:AIGoodbyeTests/SeedRealStore
SIMCTL_CHILD_AIG_DEMO=1 xcrun simctl launch <SIM> com.aigoodbye.AIGoodbye -hasAcceptedTerms YES   # demo chats too

# in the 4.0 checkout
xcodebuild build-for-testing -project AIGoodbye.xcodeproj -scheme AIGoodbye -destination "id=<SIM>" \
  -derivedDataPath <new-dd>
xcrun simctl install <SIM> <new-dd>/Build/Products/Debug-iphonesimulator/AIGoodbye.app   # over the old one
xcrun simctl launch <SIM> com.aigoodbye.AIGoodbye -hasAcceptedTerms YES                  # the migrating launch
TEST_RUNNER_AIG_UPGRADE_MANIFEST=/tmp/aig/wt2-sim/manifest.json \
  xcodebuild test-without-building -project AIGoodbye.xcodeproj -scheme AIGoodbye -destination "id=<SIM>" \
  -derivedDataPath <new-dd> -only-testing:AIGoodbyeTests/StoreUpgradeOnSimulatorTests
```

`StoreUpgradeOnSimulatorTests` is skipped unless that variable is set. It checks every
seeded chat, message and folder in the migrated store, that the picture and the
document survived the new build's launch sweeps, and that the Keychain item of the
old folder lock is gone.
