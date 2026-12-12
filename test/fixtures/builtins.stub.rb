class Integer
  #: () -> Integer
  def double
    0
  end
end

class Array
  #: () -> untyped
  def second
    nil
  end
end

class Time
  #: (Integer, Integer) -> void
  def initialize(a0, a1)
    nil
  end
  #: () -> String
  def stamp
    +""
  end
end

class Range
  #: () -> Integer
  def width
    0
  end
end

class Hash
  #: () -> Hash
  def pairs
    { nil => nil }
  end
end
