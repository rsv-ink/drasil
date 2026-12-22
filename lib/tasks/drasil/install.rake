# frozen_string_literal: true

require 'rbconfig'

namespace :drasil do
  desc 'Gera o esqueleto de um cliente de API (cliente, classe-base, parser e specs)'
  task :install do
    script = File.expand_path('../../install/install.rb', __dir__)
    # Argumentos separados: nada passa por um shell.
    system(RbConfig.ruby, script, File.dirname(script)) || abort('drasil:install failed')
  end
end
