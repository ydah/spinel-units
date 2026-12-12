class Vec
  #: (Vec) -> Vec
  def +(a0)
    self
  end
  #: (untyped) -> bool
  def ==(a0)
    true
  end
  #: (Vec) -> Integer
  def <=>(a0)
    0
  end
  #: (Integer) -> Float
  def [](a0)
    0.0
  end
  #: (Integer, Float) -> Float
  def []=(a0, a1)
    0.0
  end
  #: () -> Vec
  def -@
    self
  end
  #: () -> bool
  def !
    true
  end
  #: (Float) -> Vec
  def <<(a0)
    self
  end
  #: () -> bool
  def empty?
    true
  end
  #: (Float) -> Float
  def x=(a0)
    0.0
  end
  #: (Symbol, bool) -> bool
  def respond_to_missing?(a0, a1)
    true
  end
  #: (Float, Float) -> Vec
  def self.[](a0, a1)
    Vec.new()
  end
end
