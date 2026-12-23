# frozen_string_literal: true

require 'fileutils'

# Gera, no diretório atual, o esqueleto de um cliente de API sobre o Drasil.
install_folder = ARGV[0] or abort('usage: install.rb <install folder>')

print 'Enter gem namespace (ex: my_gem): '
gem_namespace = $stdin.gets.to_s.strip

# O namespace vira caminho de arquivo e nome de módulo: só snake_case.
unless gem_namespace.match?(/\A[a-z][a-z0-9_]*\z/)
  abort("Invalid namespace #{gem_namespace.inspect}: use snake_case letters, digits and underscores (ex: my_gem)")
end

module_name = gem_namespace.split('_').map(&:capitalize).join
replacements = {
  '{{GEM_MODULE}}' => module_name,
  '{{GEM_NAMESPACE}}' => gem_namespace,
  '{{GEM_ENV}}' => gem_namespace.upcase
}

# Cria o arquivo só se nada existir no caminho. EXCL não segue link simbólico
# nem sobrescreve: um link deixado no destino não leva a escrita para fora.
write_new = lambda do |destination, contents|
  FileUtils.mkdir_p(File.dirname(destination))
  File.open(destination, File::WRONLY | File::CREAT | File::EXCL, 0o644) { |file| file.write(contents) }
  puts "Add #{destination}"
rescue Errno::EEXIST
  puts "Skip #{destination} (already exists)"
end

render = lambda do |template, destination|
  contents = File.read(File.join(install_folder, 'templates', template))
  replacements.each { |placeholder, value| contents = contents.gsub(placeholder, value) }
  write_new.call(destination, contents)
end

copy = lambda do |source, destination|
  write_new.call(destination, File.binread(File.join(install_folder, source)))
end

render.call('gem_name.template', "lib/#{gem_namespace}.rb")
render.call('default_parser.template', "lib/#{gem_namespace}/parsers/default_parser.rb")
render.call('base.template', "lib/#{gem_namespace}/resources/base.rb")
render.call('example.template', "lib/#{gem_namespace}/resources/example.rb")
render.call('spec_helper.template', 'spec/spec_helper.rb')

copy.call('match_fixture.rb', 'spec/support/match_fixture.rb')
copy.call('mock_helper.rb', 'spec/support/mock_helper.rb')
copy.call('.rspec', '.rspec')

%w[spec/fixtures spec/resources].each { |folder| FileUtils.mkdir_p(folder) }
