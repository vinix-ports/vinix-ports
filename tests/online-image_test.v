import os
import portlib

fn test_online_feed_leaves_the_package_client_unchanged() ! {
	work := portlib.tmp('vinix-online-image-test')!
	defer {
		os.rmdir_all(work) or {}
	}
	staging := os.join_path(work, 'image')
	config_dir := os.join_path(staging, 'etc/vpac.d')
	os.mkdir_all(config_dir)!
	original := os.join_path(work, 'config.vile')
	config := os.join_path(config_dir, 'config.vile')
	offline := 'repositories = list(sync-repo("vinix", ["file:///var/lib/vinix/repository/x86_64"]))\n'
	online := 'repositories = list(sync-repo("vinix", ["https://vinix.divio.city/x86_64"]))\n'
	os.write_file(original, offline)!
	os.link(original, config)!

	portlib.configure_online_feed(staging, 'x86_64')!
	assert os.read_file(original)! == offline
	assert os.read_file(config)! == online
	portlib.configure_online_feed(staging, 'x86_64')!
	assert os.read_file(config)! == online
}
