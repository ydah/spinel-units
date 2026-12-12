module Kinds
end

class Types
  #: (Integer) -> Integer
  def alias(a0)
    0
  end
  #: () -> (String | Symbol)
  def nested_alias
    +""
  end
  #: (1, :a, "s") -> :b
  def literals(a0, a1, a2)
    :b
  end
  #: () -> [ Integer, String ]
  def tuple
    [0, +""]
  end
  #: () -> { a: Integer, ?b: String }
  def record
    { a: 0, b: +"" }
  end
  #: () -> singleton(Types)
  def singleton
    Types
  end
  #: (^(Integer) -> String) -> ^(Integer) -> String
  def lambda(a0)
    ->(a0) { +"" }
  end
  #: () -> Range[Integer]
  def range
    (0..0)
  end
  #: () -> Proc
  def proc
    ->(*) { nil }
  end
  #: () -> Regexp
  def regexp
    //
  end
  #: () -> Time
  def time
    Time.at(0)
  end
  #: () -> [ NilClass, TrueClass, FalseClass, Object ]
  def classes
    [nil, true, false, Object.new]
  end
  #: () -> top
  def top
    nil
  end
end
