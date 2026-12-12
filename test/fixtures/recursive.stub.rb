class Node
  #: (Integer, Node?) -> void
  def initialize(a0, a1)
    nil
  end
  #: () -> Node?
  def next_node
    self
  end
end

class Tree
  #: (Leaf | Tree) -> void
  def initialize(a0)
    nil
  end
end

class Leaf
end

class Forest
  #: () -> Tree
  def tree
    Tree.new(Leaf.new())
  end
  #: () -> Node
  def node
    Node.new(0, nil)
  end
end
