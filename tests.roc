#!/usr/bin/env roc
app [main!] {
	pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
}

import pf.Cmd
import pf.OsStr
import pf.Path
import pf.Stdout
import pf.System

main! = |_args| {
	host = System.target!()
	match (host.os(), host.arch()) {
		(MacOS(_), Arm64) | (Linux(_), X64) => {}
		_ => return Stdout.line!("SKIP CRC32 fuzzing (roc-fuzz supports Apple silicon macOS and x86-64 Linux)")
	}

	target = "fuzz/crc32_streaming/main.roc"
	binary = ".roc-fuzz/crc32-streaming"
	corpus = ".roc-fuzz/smoke-corpus"
	Path.create_all!(Path.utf8(corpus))?
	run!("roc", ["test", target])?
	run!("roc", ["build", "--fuzz", target, "--output=${binary}"])?
	run!(binary, ["check", "--report-dir=.roc-fuzz/check"])?
	run!(binary, ["run", corpus, "--time=1", "--runs=64", "--max-input-size=4096", "--timeout=10", "--report-dir=.roc-fuzz/smoke"])
}

run! : Str, List(Str) => Try({}, _)
run! = |program, args| {
	Stdout.line!("+ ${program} ${Str.join_with(args, " ")}")?
	Cmd.call!(OsStr.from_str(program), args.map(OsStr.from_str))
}
