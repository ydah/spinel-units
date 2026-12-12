class Base
  #: (Integer) -> void
  def initialize(a0)
    nil
  end
end

class Sub < Base
  #: () -> Base
  def base
    Base.new(0)
  end
end

class Open
end

class Open
  #: (String) -> void
  def initialize(a0)
    nil
  end
  #: () -> Open
  def again
    self
  end
end

class User
  #: () -> Sub
  def sub
    Sub.new(0)
  end
  #: () -> Open
  def open
    Open.new(+"")
  end
end
