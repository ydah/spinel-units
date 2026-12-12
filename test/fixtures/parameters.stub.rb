class Params
  #: (Integer, ?String, k: Symbol) -> void
  def initialize(a0, a1 = +"", k:)
    nil
  end
  #: (Integer, ?Integer) -> Integer
  def opt(a0, a1 = 0)
    0
  end
  #: (*Integer) -> Integer
  def rest(*a0)
    0
  end
  #: (Integer, *String, Float) -> Integer
  def trailing(a0, *a1, a2)
    0
  end
  #: (k: Integer, ?j: String) -> Integer
  def keywords(k:, j: +"")
    0
  end
  #: (Integer, **String) -> Integer
  def rest_keywords(a0, **a1)
    0
  end
  #: (?Integer) -> Params
  def self.make(a0 = 0)
    Params.new(0, +"", k: :a)
  end
end
