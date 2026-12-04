module main

import os
import net.urllib
import strings
import veb

struct Feed {
	root         string
	urls         map[string]string
	repositories map[string][]PackageRepository
	page         string
}

struct PackageRepository {
	name string
	arch string
	repo string
}

struct Context {
	veb.Context
}

fn new_feed(root string, packages []Package) !&Feed {
	mut urls := map[string]string{}
	mut repositories := map[string][]PackageRepository{}
	for arch in architectures {
		for name in index_files {
			if !os.is_file(os.join_path(root, arch, name)) {
				return error('missing ${arch}/${name}')
			}
		}
		for pkg in packages {
			if pkg.arch == arch || pkg.arch == 'any' {
				urls['${arch}/${pkg.filename}'] = pkg.url
				urls['${arch}/${pkg.filename}.sig'] = pkg.signature
				// Use only the package's validated public release repository. Old
				// signed databases may still refer to immutable previous releases.
				repo := package_repository(pkg)!
				repositories[arch] << PackageRepository{pkg.name, pkg.arch, repo}
			}
		}
	}
	return &Feed{ root: root, urls: urls, repositories: repositories, page: package_page(packages) }
}

fn package_repository(pkg Package) !string {
	parts := pkg.url.split('/')
	if parts.len != 9 || parts[..4] != ['https:', '', 'github.com', 'vinix-ports']
		|| parts[5..7] != ['releases', 'download'] || !release_token(parts[4])
		|| !release_token(pkg.name) || !release_token(pkg.version)
		|| (pkg.arch != 'any' && pkg.arch !in architectures)
		|| pkg.filename != '${pkg.name}-${pkg.version}-${pkg.arch}.pkg.tar.zst'
		|| urllib.path_unescape(parts[7])! != pkg.version
		|| urllib.path_unescape(parts[8])! != pkg.filename
		|| pkg.signature != pkg.url + '.sig' {
		return error('invalid package release repository for ${pkg.name}')
	}
	return 'vinix-ports/' + parts[4]
}

fn (app &Feed) package_url(arch string, filename string) ?string {
	if arch !in architectures { return none }
	if exact := app.urls['${arch}/${filename}'] { return exact }
	signature := filename.ends_with('.sig')
	archive := if signature { filename[..filename.len - 4] } else { filename }
	mut longest := 0
	mut result := ''
	for pkg in app.repositories[arch] {
		prefix := pkg.name + '-'
		suffix := '-${pkg.arch}.pkg.tar.zst'
		if !archive.starts_with(prefix) || !archive.ends_with(suffix)
			|| archive.len <= prefix.len + suffix.len || prefix.len <= longest {
			continue
		}
		tag := archive[prefix.len..archive.len - suffix.len]
		if !release_token(tag) { continue }
		longest = prefix.len
		result = 'https://github.com/${pkg.repo}/releases/download/${urllib.query_escape(tag)}/${urllib.query_escape(filename)}'
	}
	if result == '' { return none }
	return result
}

fn escape(text string) string {
	return text.replace_each(['&', '&amp;', '<', '&lt;', '>', '&gt;', '"', '&quot;', "'", '&#39;'])
}

fn package_page(packages []Package) string {
	mut html := strings.new_builder(4096)
	html.writeln('<!doctype html><html lang="en"><meta charset="utf-8"><title>Vinix Ports</title>')
	html.writeln('<h1>Vinix Ports</h1>')
	html.writeln('<p>Repository indexes: <a href="/x86_64/vinix.db">x86_64</a>, <a href="/aarch64/vinix.db">AArch64</a></p>')
	html.writeln('<table><thead><tr><th>Package</th><th>Version</th><th>Architecture</th><th>Description</th><th>Download</th></tr></thead><tbody>')
	for pkg in packages {
		arch := if pkg.arch == 'any' { 'x86_64' } else { pkg.arch }
		href := escape('/${arch}/${pkg.filename}')
		html.writeln('<tr><td>${escape(pkg.name)}</td><td>${escape(pkg.version)}</td>' +
			'<td>${escape(pkg.arch)}</td><td>${escape(pkg.description)}</td>' +
			'<td><a href="${href}">Package</a> <a href="${href}.sig">Signature</a></td></tr>')
	}
	html.writeln('</tbody></table></html>')
	return html.str()
}

@['/'; get]
pub fn (app &Feed) index(mut ctx Context) veb.Result {
	return ctx.html(app.page)
}

@['/:arch/:name'; get]
pub fn (app &Feed) asset(mut ctx Context, arch string, name string) veb.Result {
	if arch !in architectures {
		return ctx.not_found()
	}
	if name in index_files {
		return ctx.file(os.join_path(app.root, arch, name))
	}
	url := app.package_url(arch, name) or { return ctx.not_found() }
	return ctx.redirect(url, typ: .found)
}
