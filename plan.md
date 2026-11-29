## Approach
Do the task below in this repo. Work a free model already did is in the worktree (`git diff`): keep what is sound.

Fix screen-locker: nolimit.red the no-limit runner found 'git -C ~/src/screen-locker pull --ff-only && bash ~/s [nolimit-]

Fix this error / bring this wait under 1 s without breaking existing behaviour. Do not ask kuhy anything; take recommended answers.
done: fixed, tests green, shipped and deployed (the error no longer reproduces).

Error: nolimit.red: the no-limit runner found 'git -C ~/src/screen-locker pull --ff-only && bash ~/src/screen-locker/scripts/deploy.sh' red (deploy): make it green
Detail: exit -15 after 59.9 s: git -C ~/src/screen-locker pull --ff-only && bash ~/src/screen-locker/scripts/deploy.sh qlite3 3.5.2 (3.9.2 available) synchronized 3.4.1+2 (3.6.1+1 available) test_api 0.7.14 (0.7.15 available) timezone 0.11.1 (0.11.2 available) url_launcher_android 6.3.32 (6.3.35 available) url_launcher_ios 6.4.1 (6.4.2 available) url_launcher_linux 3.2.2 (3.2.3 available) url_launcher_macos 3.2.5 (3.2.6 available) url_launcher_windows 3.1.5 (3.1.6 available) vm_service 15.3.0 (15.4.0 available) web 1.1.1 (1.1.2 available) yaml 3.1.3 (3.1.4 available) Got dependencies! 43 packages have newer versions incompatible with dependency constraints. Try 'flutter pub outdated' for more information. Running Gradle task 'assembleDailyRelease'... Warning: Flutter support for your project's Kotlin version (2.4.10) will soon be dropped. Please upgrade your Kotlin version to a version of at least 2.4.20 soon. Alternatively, use the flag "--android-skip-build-dependency-validation" to bypass this check. Potential fix: Your project's KGP version is typically defined in the plugins block of the 'settings.gradle' file (/home/kuhy/src/screen-locker/stronglift_replacement/workout_app/android/settings.gradle), by a plugin with the id of org.jetbrains.kotlin.android. If you don't see a plugins block, your project was likely created with an older template version, in which case it is most likely defined in the top-level build.gradle file (/home/kuhy/src/screen-locker/stronglift_replacement/workout_app/android/build.gradle) by the ext.kotlin_version property.
Seen: 1x, first 2026-11-28T21:35:52+00:00, last 2026-11-28T21:35:52+00:00
Error-Signature: screen-locker:nolimit-deploy

## Acceptance criteria
C1. I run the changed thing for real and see the task satisfied.
