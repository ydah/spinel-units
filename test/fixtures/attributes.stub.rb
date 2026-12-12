class Point
  #: () -> Integer
  def x = 0
  #: (Float) -> Float
  def y=(a0)
    a0
  end
  #: () -> String
  def label = +""
  #: (String) -> String
  def label=(a0)
    a0
  end
  #: () -> Point
  def self.origin = Point.new()
  #: (Point) -> Point
  def self.origin=(a0)
    a0
  end
end
