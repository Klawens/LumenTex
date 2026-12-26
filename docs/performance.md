# LumenTex 2.2.0 performance

The largest delay in the editor came from comparing an AppKit string against the saved document multiple times per keystroke. A one-character insertion at the end of a long file could trigger Unicode normalization of the entire common prefix. LumenTex now checks the UTF-16 length first and shares the result of an exact comparison across observers.

The editor also updates a line index around each edit. The gutter, jump-to-line command and diagnostic markers reuse that index. Most prose edits skip environment scanning and label collection. SyncTeX lookups and selection word counts run off the main thread.

## Local measurements

Apple M4, macOS 27.3.1, Swift 6.4, arm64. Each pair below gives the median from each of two runs. All times are milliseconds. Lower is faster.

| Synchronous AppKit operation | 2.1.1 | 2.2.0 |
| --- | ---: | ---: |
| Insert one character at the end of a 5,000-line file | 33.4450 / 32.9902 | 0.2365 / 0.1870 |
| Move the caret by one character near the end | 1.8901 / 1.8467 | 0.1783 / 0.1770 |

The [editor harness](../scripts/editor-benchmark.swift) opens a synthetic paper and runs A–B–B–A, with a fresh process for each run. Each process discards five warm-ups and times 60 consecutive calls per operation. Spell checking and automatic compilation are off. These timings cover synchronous calls to the native editor, excluding presentation of the next frame and deferred work. A change near the beginning, a same-length replacement or an input method composition may behave differently.

| Core operation on a separate 5,000-line fixture | 2.1.1 | 2.2.0 |
| --- | ---: | ---: |
| Extract outline | 8.14 / 8.13 | 1.54 / 1.54 |
| Detect fold regions | 35.41 / 35.24 | 1.63 / 1.61 |
| Determine highlighting range | 7.50 / 7.50 | 2.07 / 2.06 |
| Count words | 22.57 / 22.21 | 17.71 / 17.51 |

The [core harness](../scripts/benchmark.swift) generates 350,750 UTF-16 units, including headings, equations and citations. It discards two warm-ups and reports the median of 11 samples. Both versions produced the same aggregate checksum. The results above describe these fixtures only. TeX engine runtime, cloud storage latency and model response time are separate.

## Reproduce on macOS

Run the following from the repository root on a Mac with a graphical session. The commands use temporary copies of both tags. The editor harness replaces the application entry point and links the same release library as the core harness. It creates a temporary project and stores its own runner preferences. A TeX distribution and a Codex account are unnecessary for these timings.

```zsh
set -e
work=$(mktemp -d)
cp scripts/editor-benchmark.swift "$work/main.swift"
for tag in v2.1.1 v2.2.0; do
    mkdir "$work/$tag"
    git archive "$tag" | tar -x -C "$work/$tag"
    (
        cd "$work/$tag"
        swift build -c release
        bin=$(swift build -c release --show-bin-path)
        swiftc -O -I "$bin" -L "$bin" -lLumenTexCore -lz \
            "$OLDPWD/scripts/benchmark.swift" -o CoreTiming
        swiftc -swift-version 5 -O -whole-module-optimization \
            -I "$bin" -L "$bin" -lLumenTexCore -lz \
            "$work/main.swift" Sources/LumenTex/UI/*.swift -o LT220Timing
    )
done
for tag in v2.1.1 v2.2.0 v2.2.0 v2.1.1; do
    echo "$tag"
    "$work/$tag/LT220Timing"
done
for tag in v2.2.0 v2.1.1 v2.2.0 v2.1.1; do
    echo "$tag"
    "$work/$tag/CoreTiming"
done
echo "Benchmark directory: $work"
```
