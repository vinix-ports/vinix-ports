module main

import os

fn run_test(name string, arguments []string) ! {
	// These are the output locations of the three explicitly built upstream
	// targets. Avoid a mutable closure capture: the pinned bootstrap compiler
	// copies that array instead of updating the enclosing scope.
	path := if name == 'tst_qaudiodecoderbackend' {
		'build/tests/auto/integration/qaudiodecoderbackend/' + name
	} else {
		'build/tests/auto/unit/multimedia/' + name.all_after('tst_') + '/' + name
	}
	if !os.is_file(path) { return error('missing built target test: ' + path) }
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	result := os.exec(['env', 'QT_QPA_PLATFORM=offscreen', 'QT_MEDIA_BACKEND=ffmpeg',
		'QT_FFMPEG_DECODING_HW_DEVICE_TYPES=,',
		'QT_PLUGIN_PATH=' + os.abs_path('build/lib/qt6/plugins') + ':' + root + '/usr/lib/qt6/plugins',
		'QT_DEBUG_PLUGINS=1', 'timeout', '120s', 'vinix-run', '--library-path',
		os.abs_path('build/lib'), path, ...arguments])
	print(result.output)
	if result.exit_code != 0 || result.output.contains('SKIP   :')
		|| !result.output.contains('PASS   :') {
		return error('target Qt Multimedia test failed or skipped: ' + name)
	}
	if name == 'tst_qaudiodecoderbackend' && !result.output.contains('::fileTest()') {
		return error('the FFmpeg audio decode case did not execute')
	}
}

fn command() ! {
	if os.args.len != 2 { return error('usage: multimedia-check prepare|check') }
	match os.args[1] {
		'prepare' {
			// The shared audio device factory already implements QAlsaAudioDevices.
			// Permit FFmpeg to use that existing backend as well as PA/PipeWire.
			path := 'qtmultimedia-everywhere-src-6.12.1/src/multimedia/configure.cmake'
			body := os.read_file(path)!
			old := 'AND (APPLE OR WIN32 OR ANDROID OR QNX OR QT_FEATURE_pulseaudio OR QT_FEATURE_pipewire)'
			if body.count(old) != 1 { return error('unexpected Qt Multimedia FFmpeg condition') }
			os.write_file(path, body.replace(old, old[..old.len - 1] + ' OR QT_FEATURE_alsa)'))!
		}
		'check' {
			run_test('tst_qaudioformat', [])!
			run_test('tst_qaudiobuffer', [])!
			// Decode the upstream real WAVE fixture and check its PCM buffers,
			// sample count, duration and completion, without a sound device.
			run_test('tst_qaudiodecoderbackend', ['fileTest'])!
		}
		else { return error('unknown multimedia check command') }
	}
}

fn main() {
	command() or {
		eprintln(err)
		exit(1)
	}
}
