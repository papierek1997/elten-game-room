require_relative 'deathmatch_lms'

# These protocol/combat tests deliberately use eligible profiles. Admission
# without a profile is covered separately by progression_professions and
# developer_session; do not install this fixture in the general harness.
module DeathmatchLevelledSessions
  class Profiles
    def profile(_name); {main: {level: 75}}; end
    def request_profiles(*, **); end
    def record(_rows); true; end
  end

  def add(name, **options)
    super
    @clients.fetch(name).instance_variable_set(:@progression, Profiles.new)
  end
end
DeathmatchSessionTest::Harness.prepend(DeathmatchLevelledSessions)
