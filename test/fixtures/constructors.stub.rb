class Point
  #: (Integer, Integer) -> void
  def initialize(a0, a1)
    nil
  end
  #: (Integer) -> Point
  def self.new(a0)
    allocate
  end
  #: () -> Integer
  def x
    0
  end
end

class Pair
  #: (String, String) -> Array[String]
  def self.new(a0, a1)
    [+""]
  end
end

class Line
  #: () -> Point
  def from
    Point.new(0)
  end
end
