import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'release-inputs.v ARCH REPO DESKTOP GRAPHICS [NATIVE] AUDITOR OUTPUT FINGERPRINT COMMIT RELEASE [--archive-coverage TSV] [--prepared-x11 DIR]', 9, 10, [], [
		'archive-coverage',
		'prepared-x11',
	])!
	legacy_layer := options.pos.len == 10
	tail := options.pos[if legacy_layer { 5 } else { 4 }..]
	inputs := portlib.ReleaseInputs{
		arch:     portlib.architecture(options.pos[0])!
		repo:     os.real_path(options.pos[1])
		desktop:  os.real_path(options.pos[2])
		graphics: os.real_path(options.pos[3])
		native:   if legacy_layer { os.real_path(options.pos[4]) } else { '' }
		auditor:  os.real_path(tail[0])
		output:   portlib.output_path(tail[1])
		pin:      tail[2]
		commit:   tail[3]
		release:  tail[4]
		coverage: options.value('archive-coverage')
		prepared: options.value('prepared-x11')
	}
	inputs.assemble()!
}
