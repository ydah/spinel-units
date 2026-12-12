module Shadow
end

class Shadow::BasicObject
end

class Shadow::Blank < Shadow::BasicObject
end

class Plain < BasicObject
  #: () -> Integer
  def size
    0
  end
end

module A
end

class A::Tag
end

module A::B
end

class A::B::Tag
end

class A::B::User
  #: () -> A::B::Tag
  def tag
    A::B::Tag.new()
  end
  #: () -> A::Tag
  def outer
    A::Tag.new()
  end
  #: () -> Array[A::B::Tag]
  def tags
    [A::B::Tag.new()]
  end
end

class A::Other
  #: () -> A::Tag
  def tag
    A::Tag.new()
  end
  #: () -> A::B::User
  def user
    A::B::User.new()
  end
end
