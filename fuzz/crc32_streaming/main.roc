app [target] {
	crc32: "../../package/main.roc",
	fuzz: platform "https://github.com/lukewilliamboswell/roc-fuzz/releases/download/0.8.0/BUNcJDHxCd7xLVSe3WBioyXqR6tm1MqXwzwGgtnmqK43.tar.zst",
}

import crc32.Crc32
import fuzz.Fuzz
import fuzz.Model

# The model keeps a most-significant-bit-first register and uses the
# unreversed IEEE polynomial. Bits enter least significant first within each
# byte, so reflecting the register at the end gives the ZIP/gzip checksum.
reference_write : U32, List(U8) -> U32
reference_write = |state, bytes| {
	var $register = state
	for byte in bytes {
		var $pending = byte
		var $bits = 8
		while $bits > 0 {
			feedback = $register.shr_wrap(31).to_u8_wrap().bitwise_xor($pending.bitwise_and(1))
			$register = $register.shl_wrap(1)
			if feedback != 0 {
				$register = $register.bitwise_xor(0x04C11DB7)
			}
			$pending = $pending.shr_wrap(1)
			$bits = $bits - 1
		}
	}
	$register
}

reference_finish : U32 -> U32
reference_finish = |state| {
	var $bits = 32
	var $remaining = state
	var $reflected = 0.U32
	while $bits > 0 {
		$reflected = $reflected.shl_wrap(1).bitwise_or($remaining.bitwise_and(1))
		$remaining = $remaining.shr_wrap(1)
		$bits = $bits - 1
	}
	$reflected.bitwise_not()
}

Action : [Write({ bytes : List(U8), offset : U64 }), Finish]

State := { stream : Crc32, reference : U32, chunks : List(List(U8)), one_shot : Try(U32, [Pending]) }.{
	# The public checksum exposes the entire 32-bit stream register after
	# final XOR, so it suffices to compare the otherwise opaque Crc32 state.
	is_eq : State, State -> Bool
	is_eq = |State.(a), State.(b)| a.stream.finish() == b.stream.finish()
		and a.reference == b.reference
		and a.chunks == b.chunks
		and a.one_shot == b.one_shot
}

# One length byte precedes each chunk. The last write takes whatever is left
# when its length exceeds the input. Zero lengths exercise empty writes, and
# later chunks remain slices of the input so their offsets can be unaligned.
decode : List(U8) -> List(Action)
decode = |bytes| {
	var $path = []
	var $cursor = 0
	while $cursor < bytes.len() {
		width = (bytes.get($cursor) ?? 0).to_u64()
		offset = $cursor + 1
		len = width.min(bytes.len() - offset)
		$path = $path.append(Write({ bytes: bytes.sublist({ start: offset, len }), offset }))
		$cursor = offset + len
	}
	$path.append(Finish)
}

has_size : Action, U64 -> Bool
has_size = |action, len| match action {
	Write(chunk) => chunk.bytes.len() == len
	Finish => Bool.False
}

machine : Model.Machine(State, Action)
machine = {
	init: State.({ stream: Crc32.empty(), reference: 0xFFFFFFFF, chunks: [], one_shot: Err(Pending) }),
	actions: |_| [], # The decoder supplies the path directly.
	step: |State.(state), action| match action {
		Write(chunk) => State.(
			{
				stream: state.stream.write(chunk.bytes),
				reference: reference_write(state.reference, chunk.bytes),
				chunks: state.chunks.append(chunk.bytes),
				one_shot: Err(Pending),
			},
		)
		Finish => State.({ ..state, one_shot: Ok(Crc32.checksum(state.chunks.join())) })
	},
	rules: [
		Model.always("streaming checksum matches the bitwise model after every write", |State.(state)| state.stream.finish() == reference_finish(state.reference)),
		Model.always(
			"one-shot checksum matches the bitwise model after all writes",
			|State.(state)| match state.one_shot {
				Ok(sum) => sum == reference_finish(state.reference)
				Err(Pending) => Bool.True
			},
		),
		Model.sometimes_step("empty chunk between data and finish", |{ before: State.(before), action, .. }| !before.chunks.is_empty() and has_size(action, 0)),
		Model.sometimes_step("seven-byte chunk", |{ action, .. }| has_size(action, 7)),
		Model.sometimes_step("eight-byte chunk", |{ action, .. }| has_size(action, 8)),
		Model.sometimes_step("nine-byte chunk", |{ action, .. }| has_size(action, 9)),
		Model.sometimes_step("fifteen-byte chunk", |{ action, .. }| has_size(action, 15)),
		Model.sometimes_step("sixteen-byte chunk", |{ action, .. }| has_size(action, 16)),
		Model.sometimes_step("seventeen-byte chunk", |{ action, .. }| has_size(action, 17)),
		Model.sometimes_step(
			"multiple blocks in one write",
			|{ action, .. }| match action {
				Write(chunk) => chunk.bytes.len() >= 32
				Finish => Bool.False
			},
		),
		Model.sometimes_step(
			"block from an unaligned byte slice",
			|{ action, .. }| match action {
				Write(chunk) => chunk.offset % 16 != 0 and chunk.bytes.len() >= 16
				Finish => Bool.False
			},
		),
		Model.sometimes_step(
			"block from an aligned byte slice",
			|{ action, .. }| match action {
				Write(chunk) => chunk.offset % 16 == 0 and chunk.bytes.len() >= 16
				Finish => Bool.False
			},
		),
	],
}

# Assemble seed inputs from chunks using the same length-byte wire format.
encode : List(List(U8)) -> List(U8)
encode = |chunks| chunks.fold([], |bytes, chunk| bytes.append(chunk.len().to_u8_wrap()).concat(chunk))

paths : List({ name : Str, bytes : List(U8) })
paths = [
	{ name: "no writes", bytes: [] },
	{ name: "IEEE check value in uneven chunks", bytes: encode(["1234".to_utf8(), [], "56789".to_utf8()]) },
	{
		name: "writes around the eight-byte boundary",
		bytes: encode([
			[0x20, 0xFF, 1, 0x82, 8, 3, 4],
			[],
			[0xAA, 0x7F, 0xEE, 0xE1, 0x80, 0xBB, 0xCC, 0xDD],
			"123456789".to_utf8(),
			"uneven blocks of bytes".to_utf8(),
		]),
	},
	{
		name: "wide writes at aligned and unaligned offsets",
		bytes: encode([
			# This payload and the two length bytes put the 16-byte chunk at offset 16.
			List.from_iter((0..=13).iter()),
			List.from_iter((16..=31).iter()),
			List.from_iter((32..=46).iter()),
			List.from_iter((64..=80).iter()),
			List.from_iter((128..=163).iter()),
		]),
	},
]

expect reference_finish(reference_write(0xFFFFFFFF, "123456789".to_utf8())) == 0xCBF43926

expect {
	runs = paths.map(|path| Model.apply(machine, decode(path.bytes)))
	reached = runs.map(|run| run.reached).join()
	runs.all(|run| run.verdict == Completed) and Model.goals(machine).all(|goal| reached.contains(goal))
}

target = Model.path_target({
	name: "crc32-streaming",
	machine,
	decode,
	examples: paths.map(|path| Fuzz.example({ name: path.name, revision: "1", make: || path.bytes })),
})
