# roc-crc32

CRC32 checksum calculation as used in ZIP, PNG, gzip etc. (ISO 3309 / IEEE 802.3). Other variants like CRC32C (Castagnoli) are not supported.

## Quick start

```roc
app [main!] {
    pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
    crc32: "https://github.com/niclas-ahden/roc-crc32/releases/download/2.0.1/GVgp4MNmCBjdtJg8j2gBdsrdsKKyx4huzRz7ZtbRaYvJ.tar.zst",
}

import pf.Stdout
import crc32.Crc32

main! = |_args| {
    # Calculate the checksum in one shot given some bytes
    one_shot = Crc32.checksum("My wife is pregnant".to_utf8())
    Stdout.line!("One-shot: ${one_shot.to_str()}")?

    # Or calculate the checksum piece by piece with `empty`, `write`, and
    # `finish`. Useful when you get the data in chunks, e.g. when reading a file.
    chunks = [
        "My wife ".to_utf8(),
        "is ".to_utf8(),
        "pregnant".to_utf8(),
    ]
    streamed = chunks.fold(Crc32.empty(), Crc32.write).finish()
    Stdout.line!("Streaming: ${streamed.to_str()}")?

    # Both of these examples will output the same checksum

    Ok({})
}
```

See [examples](examples/) for a runnable program.

## Documentation

View the brief API documentation at [https://niclas-ahden.github.io/roc-crc32/](https://niclas-ahden.github.io/roc-crc32/).

## Fuzz testing

Run `roc tests.roc` on Apple silicon macOS or x86-64 Linux. It checks the
streaming model, runs the declared examples and explores a short campaign.
The target compares the optimized CRC32 implementation against an independent
bitwise model after each chunk and checks the one-shot checksum as well.

To run a longer campaign after building the target, use
`.roc-fuzz/crc32-streaming run .roc-fuzz/campaign --time=30`.
