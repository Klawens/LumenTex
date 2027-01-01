# Publishing LumenTex

Every stable GitHub release includes the latest stable builds for both platforms. The release tag identifies the new changes. The version in each ZIP filename identifies the actual build inside.

1. Start a draft. List both platform versions in the title or at the top of the notes. Use bullets for changes and explicitly mark any unchanged build.
2. For a changed platform, update its app version, build and test it. Use the new tag's numeric version for that platform's ZIP.
3. For an unchanged platform, copy the original ZIP from the preceding stable release. Keep its bytes, filename and internal version intact. Compare its SHA-256 digest with the original asset's GitHub digest. Do not retag or rebuild that app.
4. Attach both ZIPs to the same draft before publishing. Verify that the GitHub asset sizes and SHA-256 digests match the local files. Keep the original release and assets available for in-app updates.
5. Update both READMEs with the actual platform versions and direct links to the original builds. Publish the release, verify both downloads, and check the platform-specific update result.

| Release | macOS Apple silicon | Windows x64 |
| --- | --- | --- |
| v3.0.1 | LumenTex-3.0.0-macOS-arm64.zip | LumenTex-3.0.1-Windows-x64.zip |
| v3.0.2 | LumenTex-3.0.2-macOS-arm64.zip | LumenTex-3.0.2-Windows-x64.zip |
| v3.0.3 | LumenTex-3.0.3-macOS-arm64.zip | LumenTex-3.0.2-Windows-x64.zip |

Starting with macOS 3.0.2 and Windows 3.0.1, the updaters inspect the 30 most recent releases. They match the platform, numeric tag and download URL. A copied ZIP on a newer tag does not trigger a cross-platform update. The original package remains discoverable on its own tag.
